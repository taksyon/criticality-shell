// modules/lock/Auth.qml
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Criticality
import qs.config
import qs.services

// The passkey and its check against PAM. Every lock surface types into the
// one buffer here, so it doesn't matter which screen has the keyboard.
//
// A fingerprint reader gets a PAM conversation of its own, running the whole
// time the lock is up (arm() to disarm()): PAM asks one thing at a time, so
// a stack with both would hold the passkey back until the finger gave up.
//
// A face (Howdy) gets a third. It isn't left running: the camera and its
// IR lamp come on for one look when the lock goes up, when the machine
// wakes, and when a key is pressed after a while without one.
Scope {
    id: root

    property string buffer: ""
    // idle, checking, granted, rejected, prompt (PAM asked for more),
    // lockout (too many tries), error (PAM itself failed)
    property string phase: "idle"
    // what PAM said, e.g. pam_faillock's lockout notice
    property string message: ""
    // rejected passkeys since the lock went on
    property int faults: 0
    // whether this attempt's first prompt has had the buffer
    property bool sent: false

    // the lock is up and wants the reader on
    property bool armed: false
    // the reader is waiting for a finger
    readonly property bool scanning: finger.active
    // Howdy is there to ask, and the camera is on for a look
    property bool faceReady: false
    readonly property bool looking: face.active
    property double lookedAt: 0

    // scans that ended at once (no reader, no service, fprintd down, ...);
    // a few in a row and the reader rests a while, then is tried again.
    // The usual cause: the machine went to sleep with a scan running, so
    // fprintd couldn't close the reader, and after the wake it refuses
    // every claim (already open) until it exits, which it does once
    // nothing has called it for 30 s. So a rest is never shorter than
    // that: a try sooner fails and keeps the stuck fprintd alive.
    property int duds: 0
    property double scanStarted: 0
    // a finger is enrolled (fprintd-list), so the reader is wanted
    property bool fingerEnrolled: false
    // resting after a run of failed scans (rest timer)
    property bool fingerResting: false
    // rests in this lock: each is longer, up to two minutes
    property int rests: 0
    // the service wants typing, so it isn't one for a finger: off for the lock
    property bool fingerFault: false

    // Finger misses and face looks are counted per lock (resume doesn't
    // reset them), and past the cap the reader and the camera stay off
    // until the passkey opens the lock: a finger or a face alone can't
    // be tried without end.
    readonly property int maxFingerMisses: 5
    readonly property int maxLooks: 5
    property int fingerMisses: 0
    property int looks: 0
    readonly property bool biometricsSpent: fingerMisses >= maxFingerMisses || looks >= maxLooks
    onBiometricsSpentChanged: {
        if (!biometricsSpent)
            return;
        Logger.warn("lock", "fingerprint and face off until the passkey");
        rescan.stop();
        rest.stop();
        fingerResting = false;
        if (finger.active)
            finger.abort();
        if (face.active)
            face.abort();
    }

    // what the lock screen says of the reader and the camera when they're
    // off; "" while they're working (or there's neither)
    readonly property string biometricNotice: {
        const finger = Config.lock.fingerprint && fingerEnrolled;
        const face = Config.lock.face && faceReady;
        if (biometricsSpent && (finger || face))
            return (finger && face ? "FINGERPRINT AND FACE" : finger ? "FINGERPRINT" : "FACE") + " OFF · PASSKEY REQUIRED";
        if (!finger)
            return "";
        if (fingerFault)
            return "FINGERPRINT OFF · SERVICE WANTS TYPING";
        if (fingerResting)
            return `FINGERPRINT READER NOT ANSWERING · TRYING AGAIN IN ${Math.round(rest.interval / 1000)} S`;
        return "";
    }

    readonly property bool busy: phase === "checking" || phase === "granted"
    readonly property bool fault: ["rejected", "lockout", "error"].includes(phase)

    signal succeeded
    signal rejected

    onRejected: Sounds.play(phase === "lockout" ? "lockout" : "auth-fail")

    function type(text: string): void {
        if (busy || phase === "lockout")
            return;
        if (phase === "rejected" || phase === "error")
            phase = "idle";
        Sounds.play("passkey");
        buffer += text;
        // a key after a while: someone is at the console again
        if (Date.now() - lookedAt > 15000)
            look(true);
    }

    function backspace(): void {
        if (!busy)
            buffer = buffer.slice(0, -1);
    }

    function clear(): void {
        if (!busy)
            buffer = "";
    }

    function submit(): void {
        if (busy || phase === "lockout")
            return;
        // a follow-up prompt in the same conversation
        if (pam.active && pam.responseRequired) {
            phase = "checking";
            pam.respond(buffer);
            buffer = "";
            return;
        }
        if (buffer.length === 0)
            return;
        message = "";
        sent = false;
        phase = "checking";
        if (!pam.start()) {
            phase = "error";
            message = "PAM WOULD NOT START";
        }
    }

    // `wait` (ms) holds the reader back a moment: just after a wake, while
    // what the system does about fprintd on resume is still under way
    function arm(wait = 0): void {
        if (armed)
            return;
        armed = true;
        duds = 0;
        rests = 0;
        fingerFault = false;
        fingerResting = false;
        // only with a finger enrolled: no reader, no fprintd, no scanning
        if (Config.lock.fingerprint) {
            if (wait > 0) {
                settle.interval = wait;
                settle.restart();
            } else {
                enrolled.running = true;
            }
        }
        if (Config.lock.face)
            howdy.running = true;
    }

    // one look at whoever is in front of the camera. Only looks a key asked
    // for count towards maxLooks: the ones the lock takes by itself (going
    // up, waking) would use them up over a night of wakes with no one there.
    function look(asked = false): void {
        if (!armed || !faceReady || biometricsSpent || phase === "granted" || face.active)
            return;
        lookedAt = Date.now();
        if (asked)
            looks++;
        if (!face.start())
            Logger.warn("lock", "face check would not start");
    }

    function disarm(): void {
        armed = false;
        settle.stop();
        rescan.stop();
        rest.stop();
        fingerResting = false;
        enrolled.running = false;
        if (finger.active)
            finger.abort();
        howdy.running = false;
        faceReady = false;
        if (face.active)
            face.abort();
    }

    function scan(): void {
        if (!armed || biometricsSpent || fingerFault || fingerResting || phase === "granted" || finger.active)
            return;
        scanStarted = Date.now();
        if (!finger.start())
            scanEnded("would not start");
    }

    // a scan ended without a match: start the next one
    function scanEnded(why: string): void {
        if (!armed || biometricsSpent || fingerFault)
            return;
        if (Date.now() - scanStarted < 3000) {
            if (++duds >= 3) {
                // rest, then try again: 40 s, 80, then every 2 min
                duds = 0;
                rest.interval = Math.min(120000, 40000 * Math.pow(2, rests));
                rests++;
                fingerResting = true;
                Logger.warn("lock", `fingerprint reader resting ${rest.interval / 1000} s: ${why}`);
                rest.restart();
                return;
            }
        } else {
            duds = 0;
        }
        rescan.restart();
    }

    function grant(): void {
        buffer = "";
        message = "";
        cool.stop();
        phase = "granted";
        Sounds.play("auth-ok");
        // whichever way in, the other check stops
        if (pam.active)
            pam.abort();
        if (finger.active)
            finger.abort();
        if (face.active)
            face.abort();
        succeeded();
    }

    function reset(): void {
        if (pam.active)
            pam.abort();
        buffer = "";
        phase = "idle";
        message = "";
        faults = 0;
        fingerMisses = 0;
        looks = 0;
        sent = false;
        cool.stop();
    }

    PamContext {
        id: pam

        config: Config.lock.pamService || "criticality"
        configDirectory: Config.lock.pamService ? "/etc/pam.d" : Quickshell.shellDir + "/assets/pam.d"

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;
            if (!root.sent) {
                root.sent = true;
                respond(root.buffer);
            } else {
                // a second question (OTP, ...): show it, wait for Enter
                root.buffer = "";
                root.phase = "prompt";
                root.message = message;
            }
        }

        onPamMessage: {
            if (!responseRequired && message)
                root.message = message;
        }

        onCompleted: result => {
            root.buffer = "";
            if (result === PamResult.Success) {
                root.grant();
                return;
            }
            if (result === PamResult.MaxTries) {
                root.phase = "lockout";
            } else if (result === PamResult.Failed) {
                root.phase = "rejected";
                root.faults++;
            } else {
                root.phase = "error";
            }
            root.rejected();
            cool.restart();
        }

        // PAM couldn't run the conversation at all (no such service, ...);
        // `completed` may not follow, so end the attempt here
        onError: err => {
            root.message = String(PamError.toString(err)).toUpperCase();
            root.buffer = "";
            root.phase = "error";
            root.rejected();
            cool.restart();
        }
    }

    PamContext {
        id: finger

        config: Config.lock.fingerprintPamService || "criticality-fingerprint"
        configDirectory: Config.lock.fingerprintPamService ? "/etc/pam.d" : Quickshell.shellDir + "/assets/pam.d"

        // a service that wants typing isn't a fingerprint service
        onResponseRequiredChanged: {
            if (!responseRequired)
                return;
            Logger.warn("lock", "fingerprint service asked for a response: " + message);
            root.fingerFault = true;
            abort();
        }

        // "Place your finger ..." is noise; a miss is a fault like a bad
        // passkey, a bad touch ("too short", ...) just says so
        onPamMessage: {
            if (!messageIsError || !message || !root.armed)
                return;
            const miss = /match/i.test(message);
            if (["idle", "rejected"].includes(root.phase) || (root.phase === "error" && miss)) {
                root.message = message.toUpperCase();
                if (miss) {
                    root.fingerMisses++;
                    root.phase = "rejected";
                    root.faults++;
                    root.rejected();
                }
                cool.restart();
            }
        }

        onCompleted: result => {
            if (result === PamResult.Success)
                root.grant();
            else
                root.scanEnded("result " + PamResult.toString(result));
        }

        onError: err => root.scanEnded(String(PamError.toString(err)))
    }

    PamContext {
        id: face

        config: Config.lock.facePamService || "criticality-face"
        configDirectory: Config.lock.facePamService ? "/etc/pam.d" : Quickshell.shellDir + "/assets/pam.d"

        // a service that wants typing isn't a face service
        onResponseRequiredChanged: {
            if (!responseRequired)
                return;
            Logger.warn("lock", "face service asked for a response: " + message);
            root.faceReady = false;
            abort();
        }

        // no face, or not yours, is no fault: the passkey is still there
        onCompleted: result => {
            if (result === PamResult.Success)
                root.grant();
        }

        onError: err => {
            Logger.warn("lock", "face check off until the next lock: " + PamError.toString(err));
            root.faceReady = false;
        }
    }

    // only where Howdy is installed and the service is there to ask
    Process {
        id: howdy

        command: ["sh", "-c", 'command -v howdy >/dev/null 2>&1 && test -e "$1"', "sh", face.configDirectory + "/" + face.config]
        onExited: code => {
            if (code !== 0 || !root.armed)
                return;
            root.faceReady = true;
            root.look();
        }
    }

    Process {
        id: enrolled

        command: ["fprintd-list", Quickshell.env("USER") ?? ""]
        stdout: StdioCollector {
            onStreamFinished: {
                root.fingerEnrolled = /#\d+:/.test(text);
                if (root.fingerEnrolled)
                    root.scan();
            }
        }
    }

    Timer {
        id: settle

        onTriggered: enrolled.running = true
    }

    // the reader's rest after a run of failed scans (scanEnded)
    Timer {
        id: rest

        onTriggered: {
            root.fingerResting = false;
            root.scan();
        }
    }

    Timer {
        id: rescan

        interval: root.duds > 0 ? 1500 : 250
        onTriggered: root.scan()
    }

    // a fault lamp stays lit a while, then the console settles; a lockout
    // clears too, so you can try again once PAM lets you
    Timer {
        id: cool

        interval: root.phase === "lockout" ? 30000 : 5000
        onTriggered: {
            if (root.fault)
                root.phase = "idle";
            // a prompt keeps its question
            if (root.phase === "idle")
                root.message = "";
        }
    }
}
