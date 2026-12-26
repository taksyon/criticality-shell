# tools/rig/checks/check_sysmon.py
"""The parameter display, the system monitor (services/Sysmon.qml,
modules/sysmon, the plugin's SystemMonitor). Its reader is given a /proc
and a /sys of the check's own, whose /proc/uptime is its clock, so that
every rate is known beforehand: what each tab says of them, counters that
come round at 32 bits (or at RAPL's own range) or start again, devices
pulled out and put back, a card asleep left alone, and what is not there
said in words and never as a nought. Then the window: nothing is read
while it is shut or paused, only the tab on show is read often, and its
keys, its tabs and its copying."""

import json
import os
import shutil
import time

RIG = {"group": "sysmon", "timeout": 150}

TABS = ["overview", "cpu", "memory", "gpu", "disks", "network", "power", "sensors"]
MONITOR = "Sysmon.monitor"
PANE = "Sysmon.pane"
WAIT = "…"
GPU = "sys/bus/pci/devices/0000:03:00.0/"


class Tree:
    """A machine of files under the rig's dir, and the reader put on it."""

    def __init__(self, rig, name, tab):
        self.rig = rig
        self.top = os.path.join(rig.dir, "sysmon-" + name)
        shutil.rmtree(self.top, ignore_errors=True)
        os.makedirs(self.top)
        self.clock(1000)
        rig.probe("Sysmon.tree = %s" % json.dumps(self.top))
        rig.probe("Sysmon.tab = %r" % tab)

    def path(self, path):
        return os.path.join(self.top, path)

    def write(self, path, text):
        full = self.path(path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w") as f:
            f.write(str(text) + "\n")

    def files(self, base, **files):
        for name, text in files.items():
            self.write(base + name, text)

    def link(self, path, target):
        """`path` a link to `target`, a path of the tree that is made too."""
        os.makedirs(self.path(target), exist_ok=True)
        os.makedirs(os.path.dirname(self.path(path)), exist_ok=True)
        os.symlink(self.path(target), self.path(path))

    def clock(self, seconds):
        self.write("proc/uptime", "%d.00 0.00" % seconds)

    def read(self):
        """One read of the tab on show: {plate: {row or first cell: text or cells}}."""
        before = self.rig.probe(MONITOR + ".reads")
        self.rig.probe(MONITOR + ".refresh()")
        self.rig.wait_probe(MONITOR + ".reads > %d" % before, True, 10)
        return plates(self.rig)

    def done(self):
        self.rig.probe("Sysmon.tree = ''")
        self.rig.probe(MONITOR + ".clear()")
        self.rig.probe("Sysmon.tab = 'overview'")


def plates(rig):
    out = {}
    for block in rig.probe(MONITOR + ".asText()").split("\n\n"):
        lines = [line.split("\t") for line in block.strip("\n").split("\n")]
        if lines[0][0]:
            rows = {}
            for cells in lines[1:]:
                rows[cells[0]] = cells[1] if len(cells) == 2 else cells[1:]
            out[lines[0][0]] = rows
    return out


def values(rig, key):
    return rig.probe("%s.values(%r)" % (MONITOR, key))


def want(got, **rows):
    """Every one of these rows as it should be (_ for a space)."""
    for key, text in rows.items():
        key = key.replace("_", " ")
        assert got.get(key) == text, "%s: %r, not %r, in %r" % (key, got.get(key), text, got)


def _pressure(us, avg="1.00"):
    return "some avg10=%s avg60=2.00 avg300=3.00 total=%d\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0" % (avg, us)


# ---- what each tab says -----------------------------------------------------


def check_cpu_figures(rig):
    """Load by processor, clocks, governors that differ, temperature, time
    asleep, throttling, interrupts, switches and stalls, from two reads ten
    seconds apart; a processor taken offline goes."""
    t = Tree(rig, "cpu", "cpu")
    try:
        cpu = "sys/devices/system/cpu/"

        def stat(a, b, ctxt):
            rows = ["cpu%s %d 0 0 %d 0 0 0 0 0 0" % (n, u, i) for n, (u, i) in (("", (a[0] + b[0], a[1] + b[1])), ("0", a), ("1", b))]
            t.write("proc/stat", "\n".join(rows + ["intr %d 1 2" % (ctxt * 2), "ctxt %d" % ctxt, "processes 7", "procs_running 3", "procs_blocked 0"]))

        def sleep(us):
            for n in (0, 1):
                t.files(cpu + "cpu%d/cpuidle/state0/" % n, name="C6", time=us[n], usage=100, latency=133)

        stat((1000, 1000), (1000, 1000), 5000)
        sleep((0, 0))
        t.write("proc/loadavg", "0.50 1.25 9.00 3/420 99")
        t.write("proc/pressure/cpu", _pressure(0))
        t.write("proc/interrupts", "      CPU0 CPU1\n  9: 100 100 IO-APIC 9-fasteoi acpi\nLOC: 10 10 Local timer interrupts")
        for n, mhz, governor in ((0, 1500, "performance"), (1, 2500, "powersave")):
            t.files(cpu + "cpu%d/cpufreq/" % n, scaling_cur_freq=mhz * 1000, scaling_max_freq=4000000, scaling_governor=governor,
                    energy_performance_preference="balance_power", scaling_driver="intel_pstate")
            t.files(cpu + "cpu%d/topology/" % n, core_id=n, physical_package_id=0)
            t.files(cpu + "cpu%d/thermal_throttle/" % n, core_throttle_count=0, core_throttle_total_time_ms=0, package_throttle_count=0, package_throttle_total_time_ms=0)
        t.files("sys/class/hwmon/hwmon0/", name="coretemp", temp1_input=62500, temp1_label="Package id 0", temp1_crit=100000, temp2_input=61000, temp2_label="Core 0")
        first = t.read()
        want(first["LOAD"], BUSY=WAIT)
        want(first["SCHEDULER"], CONTEXT_SWITCHES=WAIT, RUNNING_NOW="3", UP_FOR="16 min")

        t.clock(1010)
        stat((2000, 1000), (1000, 2000), 25000)
        sleep((5000000, 10000000))
        t.write("proc/pressure/cpu", _pressure(2500000))
        t.write("proc/interrupts", "      CPU0 CPU1\n  9: 600 100 IO-APIC 9-fasteoi acpi\nLOC: 10 10 Local timer interrupts")
        t.write(cpu + "cpu0/thermal_throttle/core_throttle_count", 4)
        t.write(cpu + "cpu0/thermal_throttle/core_throttle_total_time_ms", 2000)
        got = t.read()
        want(got["LOAD"], BUSY="50.0 %", PROGRAMS="50.0 %", KERNEL="0.0 %")
        want(got["SCHEDULER"], CONTEXT_SWITCHES="2.00 k/s", INTERRUPTS="4.00 k/s")
        assert got["SCHEDULER"]["LOAD 1, 5, 15 MIN"] == "0.50 / 1.25 / 9.00"
        want(got["CLOCK AND POLICY"], MEAN="2000 MHz", FASTEST_CORE="2500 MHz", GOVERNOR="performance on 1, powersave on 1", ENERGY_PREFERENCE="balance_power")
        want(got["TEMPERATURE"], PACKAGE_ID_0="62.5 °C", ITS_LIMIT="100.0 °C")
        want(got["PRESSURE STALL"], SOME_WAITING="25.0 %")
        assert got["EACH PROCESSOR"]["0"] == ["100.0 %", "1500 MHz", "4000 MHz", "61.0 °C"], got["EACH PROCESSOR"]
        assert got["EACH PROCESSOR"]["1"][:2] == ["0.0 %", "2500 MHz"], got["EACH PROCESSOR"]
        assert got["IDLE STATES"]["C6"][0] == "75.0 %" and got["IDLE STATES"]["AWAKE"][0] == "25.0 %", got["IDLE STATES"]
        # 2 s of 10, over two cores
        assert got["HELD BACK FOR HEAT"]["CORES, NOW"] == "10.0 % of the time", got["HELD BACK FOR HEAT"]
        assert got["HELD BACK FOR HEAT"]["CORES, SINCE BOOT"] == "4 times, 2 s", got["HELD BACK FOR HEAT"]
        assert got["INTERRUPTS"]["9"] == ["acpi", "50/s", "700"], got["INTERRUPTS"]
        assert values(rig, "cpu.load") == [50], values(rig, "cpu.load")

        t.clock(1020)
        t.write("proc/stat", "cpu 3500 0 0 3500\ncpu0 2500 0 0 1500")
        got = t.read()
        assert "1" not in got["EACH PROCESSOR"] and got["EACH PROCESSOR"]["0"][0] == "50.0 %", got["EACH PROCESSOR"]
    finally:
        t.done()


def check_memory_figures(rig):
    """The breakdown, the faults, swap by area, zram and what it packs."""
    t = Tree(rig, "memory", "memory")
    try:
        t.write("proc/meminfo", "\n".join("%s: %d kB" % kv for kv in {
            "MemTotal": 16 << 20, "MemFree": 2 << 20, "MemAvailable": 12 << 20, "Buffers": 0, "Cached": 9 << 20, "Shmem": 1 << 20,
            "SReclaimable": 0, "SwapTotal": 4 << 20, "SwapFree": 3 << 20, "AnonPages": 3 << 20, "Dirty": 512}.items()))
        t.write("proc/vmstat", "pgfault 1000\npgmajfault 10\npgpgin 0\noom_kill 2")
        t.write("proc/swaps", "Filename Type Size Used Priority\n/dev/zram0 partition 4194304 1048576 100")
        t.files("sys/block/zram0/", mm_stat="4194304 1048576 2097152 0 2097152 0 0 0", disksize=4 << 30, comp_algorithm="lzo [zstd] lz4")
        t.read()
        t.clock(1010)
        t.write("proc/vmstat", "pgfault 6000\npgmajfault 35\npgpgin 10240\noom_kill 2")
        got = t.read()
        want(got["MEMORY"], IN_USE="4.00 GiB", AVAILABLE="12.0 GiB", FREE="2.00 GiB", FILE_CACHE="8.00 GiB")
        want(got["WHAT HOLDS IT"], TO_BE_WRITTEN="512 KiB")
        assert got["WHAT HOLDS IT"]["PROGRAMS' OWN"] == "3.00 GiB"
        want(got["FAULTS AND RECLAIM"], PAGE_FAULTS="500/s", READ_IN="1.00 MiB/s", KILLED_FOR_MEMORY="2 since boot")
        assert got["FAULTS AND RECLAIM"]["FROM DISK (MAJOR)"] == "2.5/s"
        assert got["SWAP"]["zram0"] == ["partition", "4.00 GiB", "1.00 GiB", "100"], got["SWAP"]
        want(got["COMPRESSED MEMORY"], PACKED="4.00 to 1", BY="zstd", ZRAM0="4.00 MiB in 2.00 MiB of memory, of 4.00 GiB")
        assert values(rig, "mem.used") == [25, 25] and values(rig, "mem.swap") == [25, 25]
    finally:
        t.done()


def _stat(reads=0, rsect=0, rms=0, writes=0, wsect=0, wms=0, flight=0, busy=0, queue=0):
    return "%d 0 %d %d %d 0 %d %d %d %d %d" % (reads, rsect, rms, writes, wsect, wms, flight, busy, queue)


def check_disk_counters(rig):
    """Throughput, operations, latency, queue, temperature and what UDisks
    keeps of the drive's own record; the milliseconds come round at 32 bits;
    counters started again give no rate; a disk pulled out goes, and back
    it is not held to its old counters."""
    udisks = {"type": "a{oa{sa{sv}}}", "data": [{
        "/org/freedesktop/UDisks2/block_devices/sda": {"org.freedesktop.UDisks2.Block": {"Drive": {"type": "o", "data": "/d/one"}}},
        "/d/one": {"org.freedesktop.UDisks2.Drive.Ata": {k: {"type": "x", "data": v} for k, v in {
            "SmartSupported": True, "SmartEnabled": True, "SmartFailing": False, "SmartPowerOnSeconds": 7200, "SmartNumBadSectors": 3}.items()}}}]}
    said = os.path.join(rig.dir, "udisks.json")
    with open(said, "w") as f:
        json.dump(udisks, f)
    stub = _program(rig, "busctl", 'cat "%s"' % said)
    t = Tree(rig, "disks", "disks")
    try:
        sda = "sys/block/sda/"
        t.files(sda, size=2097152, stat=_stat(100, 0, 100, busy=4294967000, queue=4294966296))
        t.files(sda + "queue/", rotational=1, scheduler="none [bfq]", nr_requests=64)
        t.link(sda + "device", "sys/devices/ata1/0:0:0:0")
        t.write(sda + "device/model", "SPINNER 9")
        t.link("sys/class/hwmon/hwmon3/device", "sys/devices/ata1/0:0:0:0")
        t.files("sys/class/hwmon/hwmon3/", name="drivetemp", temp1_input=41000)
        # an empty card reader, and a mapped disk
        t.files("sys/block/sdb/", size=0, stat=_stat())
        t.files("sys/block/dm-0/", size=4096, stat=_stat())
        t.write("sys/block/dm-0/dm/name", "vault")
        t.read()
        rig.wait_for(lambda: t.read()["THE DRIVE"].get("SMART") == "no warning", 10, what="what UDisks says")

        t.clock(1010)
        # both of the counted milliseconds have come round: 1000 ms busy of
        # 10 s, 5000 ms waited
        t.write(sda + "stat", _stat(200, 20480, 600, flight=2, busy=704, queue=4000))
        got = t.read()
        want(got["SDA"], READ="1.00 MiB/s", WRITTEN="0 B/s", BUSY="10.0 %", IN_FLIGHT_NOW="2")
        assert got["SDA"]["QUEUE, MEAN"] == "0.50", got["SDA"]
        want(got["OPERATIONS"], READS="10/s", WRITES="0/s")
        want(got["LATENCY"], A_READ_TAKES="5.00 ms", A_WRITE_TAKES="none made")
        want(got["THE DRIVE"], TEMPERATURE="41.0 °C", SIZE="1.00 GiB", KIND="spinning disk", SCHEDULER="bfq, 64 requests", POWERED_ON="2 h 0 min", BAD_SECTORS="3")
        assert "SDB" not in got, "an empty card reader is shown: %r" % got
        assert got["MAPPED AND VIRTUAL"]["dm-0"][0] == "vault", got["MAPPED AND VIRTUAL"]
        assert values(rig, "disk.sda.read") == [1048576], values(rig, "disk.sda.read")

        # started again from nothing (reads 200 to 10): no rate this once
        t.clock(1020)
        t.write(sda + "stat", _stat(10, 100, 10, busy=5, queue=5))
        want(t.read()["SDA"], READ=WAIT, BUSY=WAIT)
        t.clock(1030)
        t.write(sda + "stat", _stat(20, 120, 20, busy=5, queue=5))
        want(t.read()["SDA"], READ="1.00 KiB/s", BUSY="0.0 %")
        # and again with the milliseconds so far on that they might have
        # come round: the reads gone back say that they did not
        t.clock(1032)
        t.write(sda + "stat", _stat(300, 120, 20, busy=3000000000, queue=3000000000))
        t.read()
        t.clock(1034)
        t.write(sda + "stat", _stat(20, 120, 20, busy=5, queue=5))
        got = t.read()["SDA"]
        want(got, BUSY=WAIT)
        assert got["QUEUE, MEAN"] == WAIT, got

        # pulled out
        t.clock(1040)
        os.rename(t.path("sys/block/sda"), t.path("sda-out"))
        got = t.read()
        assert "SDA" not in got, got
        assert "No disk on this machine" in rig.probe(MONITOR + ".asText()")
        # and back, its counters further on
        t.clock(1050)
        os.rename(t.path("sda-out"), t.path("sys/block/sda"))
        t.write(sda + "stat", _stat(20000, 99999999, 20, busy=500, queue=500))
        want(t.read()["SDA"], READ=WAIT, BUSY=WAIT)
        assert max(v for v in values(rig, "disk.sda.read") if v is not None) == 1048576, values(rig, "disk.sda.read")
    finally:
        os.remove(stub)
        t.done()


def check_smart_holds_nothing_up_and_is_the_drives_own(rig):
    """UDisks taking its time stops no reading, and what it says is on show
    as it comes, with no reading more. A drive put in another's place, or
    taken out for one like it, has none of the old one's record."""
    said, go, asked = (os.path.join(rig.dir, "udisks-" + n) for n in ("said.json", "go", "asked"))

    def record(failing, hours):
        with open(said, "w") as f:
            json.dump({"type": "a{oa{sa{sv}}}", "data": [{
                "/org/freedesktop/UDisks2/block_devices/sda": {"org.freedesktop.UDisks2.Block": {"Drive": {"type": "o", "data": "/d/one"}}},
                "/d/one": {"org.freedesktop.UDisks2.Drive.Ata": {k: {"type": "x", "data": v} for k, v in {
                    "SmartSupported": True, "SmartEnabled": True, "SmartFailing": failing, "SmartPowerOnSeconds": hours * 3600}.items()}}}]}, f)

    def times():
        with open(asked) as f:
            return len(f.readlines())

    def smart():
        return plates(rig)["THE DRIVE"].get("SMART")

    # (it answers once let go; the monitor gives it five seconds)
    stub = _program(rig, "busctl", 'echo >> "%s"\nwhile [ ! -e "%s" ]; do sleep 0.05; done\ncat "%s"' % (asked, go, said))
    record(True, 2)
    t = Tree(rig, "smart", "disks")
    try:
        sda = "sys/block/sda/"
        t.files(sda, size=2097152, stat=_stat())
        t.link(sda + "device", "sys/devices/ata1/0:0:0:0")
        t.write(sda + "device/model", "OLD ONE")
        want(t.read()["THE DRIVE"], SMART=WAIT)
        rig.wait_for(lambda: times() == 1, 5, what="busctl asked")
        t.clock(1002)
        t.write(sda + "stat", _stat(20, 4096, 20))
        got = t.read()
        want(got["SDA"], READ="1.00 MiB/s")
        want(got["THE DRIVE"], SMART=WAIT)
        reads = rig.probe(MONITOR + ".reads")
        open(go, "w").close()
        rig.wait_for(lambda: smart() == "failing", 5, what="what UDisks says")
        want(plates(rig)["THE DRIVE"], POWERED_ON="2 h 0 min")
        assert rig.probe(MONITOR + ".reads") == reads, "it read once more to show it"
        t.clock(1004)
        want(t.read()["THE DRIVE"], SMART="failing")
        assert times() == 1, "asked at every read"

        # another drive in its place, between two reads
        os.remove(go)
        record(False, 700)
        t.write(sda + "device/model", "NEW ONE")
        t.clock(1006)
        want(t.read()["THE DRIVE"], SMART=WAIT)
        open(go, "w").close()
        rig.wait_for(lambda: smart() == "no warning", 5, what="what UDisks says of the new one")
        want(plates(rig)["THE DRIVE"], POWERED_ON="29 d 4 h")
        assert times() == 2, times()

        # out, and one just like it in
        os.remove(go)
        record(True, 9)
        os.rename(t.path("sys/block/sda"), t.path("sda-out"))
        t.clock(1008)
        assert "SDA" not in t.read()
        os.rename(t.path("sda-out"), t.path("sys/block/sda"))
        t.clock(1010)
        want(t.read()["THE DRIVE"], SMART=WAIT)
        open(go, "w").close()
        rig.wait_for(lambda: smart() == "failing", 5, what="what UDisks says of the third")
    finally:
        open(go, "w").close()
        os.remove(stub)
        t.done()


def check_smart_of_a_drive_put_in_soon_after_a_boot(rig):
    """A drive that comes is asked of at once, and again ten seconds on (UDisks
    takes a moment to read it), not before, though the machine is up for less
    than the five minutes between two askings."""
    said, asked = (os.path.join(rig.dir, "udisks-soon-" + n) for n in ("said.json", "asked"))
    with open(said, "w") as f:
        json.dump({"type": "a{oa{sa{sv}}}", "data": [{}]}, f)

    def times():
        with open(asked) as f:
            return len(f.readlines())

    stub = _program(rig, "busctl", 'echo >> "%s"\ncat "%s"' % (asked, said))
    t = Tree(rig, "smart-soon", "disks")
    try:
        def drive(name, ata):
            t.files("sys/block/%s/" % name, size=2097152, stat=_stat())
            t.link("sys/block/%s/device" % name, "sys/devices/%s/0:0:0:0" % ata)
            t.write("sys/block/%s/device/model" % name, "DRIVE " + name)

        t.clock(40)
        drive("sda", "ata1")
        t.read()
        rig.wait_for(lambda: times() == 1, 5, what="busctl asked")
        rig.settle(0.5)
        t.clock(42)
        drive("sdb", "ata2")
        for clock, n in ((42, 2), (46, 2), (53, 3), (60, 3)):
            t.clock(clock)
            t.read()
            rig.wait_for(lambda: times() >= n, 5, what="busctl asked %d times" % n)
            rig.settle(0.5)
            assert times() == n, "asked %d times by %d s up, not %d" % (times(), clock, n)
    finally:
        os.remove(stub)
        t.done()


def _net(rows):
    return "Inter-| Receive | Transmit\n face |bytes\n" + "\n".join(
        "%6s: %d %d %d %d 0 0 0 0 %d %d 0 0 0 0 0 0" % ((name,) + tuple(v)) for name, v in rows.items())


def check_network_counters(rig):
    """Throughput, packets, errors and drops by adapter, a virtual one
    apart; a driver loaded anew gives no rate; an adapter unplugged goes."""
    t = Tree(rig, "network", "network")
    try:
        t.link("sys/class/net/eth9/device", "sys/devices/pci0/nic")
        t.files("sys/class/net/eth9/", operstate="up", speed=1000, duplex="full", mtu=1500, carrier_down_count=1)
        t.write("sys/class/net/tun0/operstate", "unknown")
        t.write("proc/net/snmp", "Tcp: InSegs OutSegs RetransSegs CurrEstab\nTcp: 0 0 0 4")
        t.write("proc/net/dev", _net({"eth9": (0, 0, 0, 5, 0, 0), "tun0": (0, 0, 0, 0, 0, 0)}))
        t.read()
        t.clock(1010)
        t.write("proc/net/dev", _net({"eth9": (10485760, 1000, 20, 5, 10240, 100), "tun0": (10240, 1, 0, 0, 0, 0)}))
        t.write("proc/net/snmp", "Tcp: InSegs OutSegs RetransSegs CurrEstab\nTcp: 1000 500 30 4")
        got = t.read()
        want(got["ETH9"], IN="1.00 MiB/s", OUT="1.00 KiB/s", LINK="1000 Mb/s, full duplex", LINK_LOST="once", MTU="1500")
        want(got["PACKETS"], IN="100/s", OUT="10/s", ERRORS_IN="2/s, 20 since boot", DROPPED_IN="0/s, 5 since boot")
        want(got["TCP AND UDP"], TCP_CONNECTIONS="4", SEGMENTS_IN="100/s", SENT_AGAIN="3/s")
        assert got["VIRTUAL INTERFACES"]["tun0"] == ["up", "1.00 KiB/s", "0 B/s", "0"], got["VIRTUAL INTERFACES"]
        assert values(rig, "net.rx") == [1048576], "the virtual one is counted twice: %r" % values(rig, "net.rx")

        t.clock(1020)
        t.write("proc/net/dev", _net({"eth9": (10, 1, 0, 0, 10, 1)}))
        got = t.read()
        want(got["ETH9"], IN=WAIT, OUT=WAIT)
        assert "VIRTUAL INTERFACES" not in got, got

        # started again from a count between 2^31 and 2^32: these are of 64
        # bits, and it has not come round
        t.clock(1022)
        t.write("proc/net/dev", _net({"eth9": (3000000000, 1, 0, 0, 3000000000, 1)}))
        t.read()
        t.clock(1024)
        t.write("proc/net/dev", _net({"eth9": (1000, 1, 0, 0, 1000, 1)}))
        want(t.read()["ETH9"], IN=WAIT, OUT=WAIT)

        t.clock(1030)
        t.write("proc/net/dev", _net({}))
        shutil.rmtree(t.path("sys/class/net/eth9"))
        got = t.read()
        assert "ETH9" not in got and "No network adapter on this machine" in got["NETWORK"], got
    finally:
        t.done()


def check_power_figures(rig):
    """The battery's draw and what is left of it, the supplies, and RAPL:
    its counter comes round at a range of its own, and shut to all but
    root it is said so."""
    t = Tree(rig, "power", "power")
    try:
        rapl = "sys/class/powercap/intel-rapl:0/"

        def battery(**more):
            facts = dict(TYPE="Battery", STATUS="Discharging", VOLTAGE_NOW=12000000, POWER_NOW=10000000, ENERGY_NOW=25000000,
                         ENERGY_FULL=40000000, ENERGY_FULL_DESIGN=50000000, CAPACITY=62, CYCLE_COUNT=300)
            facts.update(more)
            t.write("sys/class/power_supply/BAT0/uevent", "\n".join("POWER_SUPPLY_%s=%s" % kv for kv in facts.items()))

        battery()
        t.write("sys/class/power_supply/AC/uevent", "POWER_SUPPLY_TYPE=Mains\nPOWER_SUPPLY_ONLINE=0")
        t.write("sys/class/power_supply/hidpp_battery_0/uevent", "POWER_SUPPLY_TYPE=Battery\nPOWER_SUPPLY_SCOPE=Device\nPOWER_SUPPLY_MODEL_NAME=Mouse\nPOWER_SUPPLY_CAPACITY=80")
        t.files(rapl, name="package-0", energy_uj=262000000000, max_energy_range_uj=262143328850)
        t.read()
        t.clock(1010)
        # 143.328850 J to the end of the range, 6.671150 more: 150 J in 10 s
        t.write(rapl + "energy_uj", 6671150)
        got = t.read()
        want(got["BAT0"], THE_MACHINE_DRAWS="10.0 W", CHARGE="62.0 %", VOLTAGE="12.000 V", HOLDS="25.00 of 40.00 Wh", OF_ITS_NEW_SIZE="80.0 %", EMPTY_IN="2 h 30 min", CYCLES="300")
        assert got["PROCESSOR POWER"]["PACKAGE-0"] == "15.0 W", got["PROCESSOR POWER"]
        assert got["SUPPLIES"]["AC"][:2] == ["Mains", "nothing"], got["SUPPLIES"]
        want(got["OTHER BATTERIES"], MOUSE="80 %")

        t.clock(1020)
        battery(STATUS="Charging")
        os.chmod(t.path(rapl + "energy_uj"), 0)
        got = t.read()
        want(got["BAT0"], CHARGING_AT="10.0 W", FULL_IN="1 h 30 min")
        assert "The energy counters are open to root alone here" in got["PROCESSOR POWER"], got["PROCESSOR POWER"]
        assert "PACKAGE-0" not in got["PROCESSOR POWER"], got["PROCESSOR POWER"]
    finally:
        t.done()


def check_sensors_come_and_go(rig):
    """Every chip's sensors with the lowest and highest seen; one that is
    not wired up is left out, a fan that stands is said to; a chip
    unplugged goes, the next one's figures its own."""
    t = Tree(rig, "sensors", "sensors")
    try:
        t.files("sys/class/hwmon/hwmon1/", name="stick", temp1_input=30000)
        t.link("sys/class/hwmon/hwmon1/device", "sys/devices/usb1")
        t.files("sys/class/hwmon/hwmon2/", name="board", temp1_input=50000, temp1_label="VRM", temp1_crit=90000, temp2_input=-273150,
                fan1_input=0, fan2_input=1200, in0_input=1234, curr1_input=2500, power1_input=7500000)
        t.write("sys/class/hwmon/hwmon4/name", "mute")
        t.read()
        t.clock(1010)
        t.write("sys/class/hwmon/hwmon2/temp1_input", 95000)
        got = t.read()
        board = got["BOARD"]
        assert board["VRM"] == ["95.0 °C", "50.0 °C", "95.0 °C", "90.0 °C"], board
        assert "temp 2" not in board, board
        assert [board[k][0] for k in ("fan 1", "fan 2", "volts 0", "current 1", "power 1")] == ["stopped", "1200 RPM", "1.234 V", "2.500 A", "7.50 W"], board
        assert rig.probe("%s.plates.find(p => p.title === 'BOARD').rows.count" % MONITOR) == 6
        assert "mute gives no reading" in got["SILENT CHIPS"], got
        t.clock(1020)
        shutil.rmtree(t.path("sys/class/hwmon/hwmon1"))
        got = t.read()
        assert "STICK" not in got and "BOARD" in got, got
        # the overview names the hottest
        rig.probe("Sysmon.tab = 'overview'")
        got = t.read()["SENSORS"]
        want(got, HOTTEST="95.0 °C", WHERE="board VRM", FANS="stopped, 1200 RPM", ALARMS="1")
    finally:
        t.done()


def _program(rig, name, body):
    """A stand-in program, first on the shell's PATH."""
    path = os.path.join(rig.dir, "bin", name)
    with open(path, "w") as f:
        f.write("#!/bin/sh\n%s\n" % body)
    os.chmod(path, 0o755)
    return path


def check_card_asleep_is_left_alone(rig):
    """A graphics card the kernel put to sleep has none of its own files
    read, nor its sensors': seen in when each was last read. Awake, it is
    read, though no oftener than lets it sleep again. xe's clocks and the
    time its GT slept are read too, a GT powered down said to be asleep."""
    t = Tree(rig, "gpu", "gpu")
    try:
        t.files(GPU, vendor="0x1002", gpu_busy_percent=37, mem_info_vram_used=1 << 30, mem_info_vram_total=4 << 30, pp_dpm_sclk="0: 200Mhz\n1: 1800Mhz *", boot_vga=0)
        t.write(GPU + "class", "0x030000")
        t.files(GPU + "power/", runtime_status="suspended", control="auto")
        t.link("sys/class/hwmon/hwmon5/device", GPU.rstrip("/"))
        t.files("sys/class/hwmon/hwmon5/", name="amdgpu", temp1_input=48000, temp1_label="edge")
        xe = "sys/bus/pci/devices/0000:00:02.0/"
        t.files(xe, vendor="0x8086", boot_vga=1)
        t.write(xe + "class", "0x030000")
        t.write(xe + "tile0/gt0/gtidle/idle_residency_ms", 1000)
        t.files(xe + "tile0/gt0/freq0/", act_freq=0, max_freq=2000)
        own = [t.path(GPU + f) for f in ("gpu_busy_percent", "mem_info_vram_used", "pp_dpm_sclk")] + [t.path("sys/class/hwmon/hwmon5/temp1_input")]

        def untouched():
            """The files not read since they were marked: an access time
            before the write's is put on at the next read (relatime)."""
            return [os.path.basename(p) for p in own if os.stat(p).st_atime == 1000]

        def mark():
            for p in own:
                os.utime(p, (1000, 2000))

        mark()
        t.read()
        t.clock(1010)
        t.write(xe + "tile0/gt0/gtidle/idle_residency_ms", 8500)
        got = t.read()
        card = got["RADEON · 0000:03:00.0"]
        assert list(card) == ["Asleep. It is not read, as reading would wake it"], card
        intel = got["INTEL · 0000:00:02.0"]
        want(intel, GT0_AWAKE="25.0 %")
        want(got["CLOCKS"], GT0="asleep", GT0_UP_TO="2000 MHz")
        # every other reader of it too
        for tab in ("sensors", "overview"):
            rig.probe("Sysmon.tab = %r" % tab)
            t.read()
        assert len(untouched()) == len(own), "a card asleep was read: only %r left alone" % untouched()

        rig.probe("Sysmon.tab = 'gpu'")
        t.clock(1020)
        t.write(GPU + "power/runtime_status", "active")
        got = t.read()
        want(got["RADEON · 0000:03:00.0"], BUSY="37.0 %", ITS_MEMORY="1.00 GiB of 4.00 GiB", READ_EVERY="10 s, so that it can sleep")
        assert "48.0 °C" in rig.probe(MONITOR + ".asText()")
        assert not untouched(), "the look at access times shows nothing here: %r" % untouched()
        # again two seconds on: as it was, unread
        mark()
        t.write(GPU + "gpu_busy_percent", 90)
        mark()
        t.clock(1022)
        want(t.read()["RADEON · 0000:03:00.0"], BUSY="37.0 %")
        assert len(untouched()) == len(own), "it was read again after 2 s: only %r left alone" % untouched()
        t.clock(1031)
        want(t.read()["RADEON · 0000:03:00.0"], BUSY="90.0 %")
    finally:
        t.done()


def check_what_is_absent_is_said(rig):
    """On a machine with none of it every tab says so in words, and has
    no nought to show for it."""
    t = Tree(rig, "none", "overview")
    try:
        for tab in TABS:
            rig.probe("Sysmon.tab = %r" % tab)
            t.read()
            t.clock(2000 + TABS.index(tab))
            t.read()
            text = rig.probe(MONITOR + ".asText()")
            assert text.strip(), "nothing at all on %s" % tab
            notes = rig.probe("%s.plates.map(p => p.note)" % MONITOR)
            assert any(notes), "%s says nothing of what is missing: %r" % (tab, text)
            for line in text.split("\n"):
                cell = line.split("\t")[-1]
                assert "\t" not in line or not cell.startswith("0"), "a nought on %s: %r" % (tab, line)
            assert "nan" not in text.lower(), text
    finally:
        t.done()


# ---- the window --------------------------------------------------------------


def _open(rig, tab="overview"):
    rig.ipc("sysmon", "open", tab)
    rig.wait_probe("Sysmon.open", True)
    rig.wait_probe(PANE + " !== null", True, 10)
    rig.wait_probe("Sysmon.sampling", True, 10)
    # (sway gives a window the clicks after the first: one on its header)
    rig.wait_for(lambda: rig.spot("text", "PARAMETER DISPLAY", top=PANE), 10, what="the window's name")
    _click(rig, "text", "PARAMETER DISPLAY")
    rig.settle(0.3)


def _shut(rig):
    rig.ipc("sysmon", "close")
    rig.wait_probe("Sysmon.open", False)
    rig.probe("Sysmon.paused = false")
    rig.probe("Sysmon.tab = 'overview'")


def _rect(rig):
    last = [None]

    def still():
        now = next((w["rect"] for w in rig.windows() if w["title"] == "Parameter display"), None)
        same = now is not None and now == last[0]
        last[0] = now
        return same

    rig.wait_for(still, 10, interval=0.2, what="the window still")
    return last[0]


def _click(rig, key, value):
    at = rig.spot(key, value, top=PANE)
    assert at, "no %r in the window" % value
    rect = _rect(rig)
    rig.click(round(rect[0] + at[0]), round(rect[1] + at[1]))


def _reads(rig, seconds):
    before = rig.probe(MONITOR + ".reads")
    time.sleep(seconds)
    return rig.probe(MONITOR + ".reads") - before


def check_reads_only_while_seen(rig):
    """Shut, nothing is read; open, the tab on show is read every
    interval and the others ten seconds apart; paused, or the screens off,
    nothing; shut again, what was read is let go."""
    mark = rig.mark()
    assert rig.probe("Sysmon.sampling") is False
    assert _reads(rig, 1.5) == 0, "it reads with the window shut"
    rate = rig.probe("Config.sysmon.interval")
    rig.probe("Config.sysmon.interval = 500")
    try:
        _open(rig, "cpu")
        rig.wait_probe("%s.values('cpu.load').length > 5" % MONITOR, True, 15)
        cpu, memory = (len(values(rig, k)) for k in ("cpu.load", "mem.used"))
        assert 1 <= memory <= 3, "the memory, not on show, was read %d times to the CPU's %d" % (memory, cpu)
        assert rig.probe("root.find(%s, 'objectName', 'sysmonChart')?.paints ?? 0" % PANE) > 2, "the chart is not drawn as it is read"

        _click(rig, "objectName", "sysmonPause")
        rig.wait_probe("[Sysmon.paused, Sysmon.sampling]", [True, False])
        rig.settle(0.5)
        assert _reads(rig, 1.5) == 0, "it reads while paused"
        assert len(values(rig, "cpu.load")) > 5, "the pause let go of what was read"
        rig.key("space")
        rig.wait_probe("[Sysmon.paused, Sysmon.sampling]", [False, True])
        rig.wait_for(lambda: _reads(rig, 0.6) > 0, 5, what="it to read again")

        rig.probe("Idle.screensOff = true")
        try:
            rig.wait_probe("Sysmon.sampling", False)
            rig.settle(0.5)
            assert _reads(rig, 1.5) == 0, "it reads with the screens off"
        finally:
            rig.probe("Idle.screensOff = false")
        rig.wait_probe("Sysmon.sampling", True)
    finally:
        _shut(rig)
        rig.probe("Config.sysmon.interval = %s" % rate)
    rig.wait_probe("[Sysmon.sampling, %s.plates.length, %s.values('cpu.load').length]" % (MONITOR, MONITOR), [False, 0, 0], 5)
    assert _reads(rig, 1.5) == 0, "it reads with the window shut again"
    assert not rig.log_errors(since=mark)


def check_paused_a_new_tab_has_its_rates(rig):
    """A tab first shown while paused is read twice, for its rates, and no
    more; shown again it is not read at all."""
    mark = rig.mark()
    try:
        _open(rig, "memory")
        rig.wait_probe(MONITOR + ".reads > 2", True, 10)
        rig.key("space")
        rig.wait_probe("[Sysmon.paused, Sysmon.sampling]", [True, False])
        rig.settle(0.6)
        before = rig.probe(MONITOR + ".reads")
        rig.probe("Sysmon.tab = 'cpu'")
        # (the interrupts by source are counted only for the tab on show, so
        # its first read has no rate for them)
        rig.wait_for(lambda: plates(rig)["INTERRUPTS"], 5, what="the CPU tab")
        rig.wait_for(lambda: all(row[1] != WAIT for row in plates(rig)["INTERRUPTS"].values()), 5, what="the CPU tab's rates")
        rig.settle(0.6)
        assert rig.probe(MONITOR + ".reads") == before + 2
        assert _reads(rig, 1.5) == 0, "it goes on reading while paused"
        rig.probe("Sysmon.tab = 'memory'")
        rig.probe("Sysmon.tab = 'cpu'")
        assert _reads(rig, 1) == 0, "a tab that has its rates is read again while paused"
    finally:
        _shut(rig)
    assert not rig.log_errors(since=mark)


def check_paused_too_soon_it_still_has_its_rates(rig):
    """Paused between a tab's first read and its second, which is what gives
    the rates, it reads that one all the same, and no more."""
    mark = rig.mark()
    try:
        _open(rig, "memory")
        rig.wait_probe(MONITOR + ".reads > 2", True, 10)
        rig.key("space")
        rig.wait_probe("[Sysmon.paused, Sysmon.sampling]", [True, False])
        rig.settle(0.6)
        # (all in the shell's own time, a round trip being as long as the
        # wait for the second read: paused as the first read comes in)
        before = rig.probe(MONITOR + ".reads")
        rig.probe("(m => { const once = () => { m.sampled.disconnect(once); Sysmon.paused = true; }; m.sampled.connect(once);"
                  " Sysmon.tab = 'cpu'; m.clear(); Sysmon.paused = false; })(%s) ?? 0" % MONITOR)
        rig.wait_probe("Sysmon.paused && %s.reads > %d" % (MONITOR, before), True, 5)
        rig.wait_for(lambda: plates(rig)["INTERRUPTS"], 5, what="the CPU tab")
        rig.wait_for(lambda: all(row[1] != WAIT for row in plates(rig)["INTERRUPTS"].values()), 5, what="the CPU tab's rates")
        rig.settle(0.6)
        assert _reads(rig, 1.5) == 0, "it goes on reading while paused"
    finally:
        _shut(rig)
    assert not rig.log_errors(since=mark)


def check_heat_chart_keeps_a_burst(rig):
    """Each processor's load over time, with several readings to a pixel:
    one of them busy still shows, in its own band alone."""
    span = rig.probe("Config.sysmon.span")
    chart = "root.find(%s, 'heat', true)" % PANE
    t = Tree(rig, "heat", "cpu")
    try:
        ticks = [0, 0]

        def step(clock, busy):
            t.clock(clock)
            for i, share in enumerate(busy):
                ticks[i] += share
            t.write("proc/stat", "\n".join("cpu%s %d 0 0 %d" % (n, u, clock * 100 - u) for n, u in (("", ticks[0]), ("0", ticks[0]), ("1", ticks[1]))))

        rig.probe("Config.sysmon.span = 3600")
        _open(rig, "cpu")
        rig.key("space")
        rig.wait_probe("[Sysmon.paused, Sysmon.sampling]", [True, False])
        rig.settle(0.6)
        for n in (0, 1):
            t.write("sys/devices/system/cpu/cpu%d/topology/core_id" % n, n)
        step(1001, (0, 0))
        t.read()
        step(1002, (0, 0))
        t.read()
        rig.wait_probe("%s?.traces.length ?? 0" % chart, 2, 5)
        width = rig.probe(chart + ".width")
        # the burst's second well inside a pixel: `ago` its end, seconds
        # before the last reading
        ago = next(k for k in range(70, 90) if 0.05 < (width - (k + 1) * width / 3600) % 1 < 0.95 - width / 3600)
        step(1003, (0, 0))
        t.read()
        step(1004, (0, 100))
        t.read()
        step(1005, (0, 0))
        t.read()
        # (over 25 s with nothing read would be a gap)
        for later in (20, 40, 60, ago):
            step(1004 + later, (0, 0))
            t.read()
        assert values(rig, "cpu.core.1")[-6:] == [100, 0, 0, 0, 0, 0], values(rig, "cpu.core.1")
        rig.settle(0.5)
        at = rig.probe("(c => { const p = c.mapToItem(null, 0, 0); return [p.x, p.y, c.height]; })(%s)" % chart)
        rect = _rect(rig)
        x, y = rect[0] + at[0] + width - ago * width / 3600, rect[1] + at[1]
        for band, shows in ((0, False), (1, True)):
            top = y + (band + 0.5) * at[2] / 2
            seen = rig.image((round(x) - 4, round(top) - 2, 8, 4))
            shades = [sum(seen.pixel(i, 2)[:3]) for i in range(seen.width)]
            assert (max(shades) - min(shades) > 60) is shows, "processor %d: %r" % (band, shades)
    finally:
        _shut(rig)
        rig.probe("Config.sysmon.span = %s" % span)
        t.done()


def check_keys_tabs_and_copying(rig):
    """The tabs by click, digit and arrow; RATE and SPAN step the
    settings; a click on a row copies its value and COPY the whole tab;
    a plate of the overview opens its tab."""
    mark = rig.mark()
    rate, span = rig.probe("[Config.sysmon.interval, Config.sysmon.span]")
    assert rig.probe("Sysmon.tabs.map(t => t.key)") == TABS
    t = Tree(rig, "keys", "overview")
    try:
        t.files("sys/class/power_supply/BAT0/", uevent="POWER_SUPPLY_TYPE=Battery\nPOWER_SUPPLY_STATUS=Full\nPOWER_SUPPLY_CYCLE_COUNT=4321")
        _open(rig)
        _click(rig, "objectName", "sysmonName-gpu")
        rig.wait_probe("Sysmon.tab", "gpu")
        for digit, tab in enumerate(TABS, 1):
            rig.key(str(digit))
            rig.wait_probe("Sysmon.tab", tab)
            rig.wait_probe("%s.plates.length > 0" % MONITOR, True, 5)
        rig.key("Right")
        rig.wait_probe("Sysmon.tab", "overview")
        rig.key("Left")
        rig.key("Left")
        rig.wait_probe("Sysmon.tab", "power")
        _click(rig, "text", "DISKS")
        rig.wait_probe("Sysmon.tab", "disks")
        rig.wait_for(lambda: rig.spot("text", "No disk on this machine.", top=PANE), 5, what="the word for no disk")

        rig.probe("[Config.sysmon.interval, Config.sysmon.span] = [1000, 120]")
        rig.key("r")
        rig.wait_probe("[Config.sysmon.interval, %s.interval]" % MONITOR, [2000, 2000])
        rig.key("s")
        rig.wait_probe("[Config.sysmon.span, %s.span]" % MONITOR, [300, 300])

        rig.probe("Sysmon.tab = 'power'")
        rig.wait_for(lambda: rig.spot("text", "4321", top=PANE), 5, what="the battery's cycles")
        _click(rig, "text", "4321")
        rig.wait_probe(PANE + ".said", "4321", 3)
        rig.wait_probe("Quickshell.clipboardText", "4321", 3)
        _click(rig, "objectName", "sysmonCopy")
        rig.wait_probe("Quickshell.clipboardText.includes('CYCLES\\t4321')", True, 3)
    finally:
        _shut(rig)
        rig.probe("[Config.sysmon.interval, Config.sysmon.span] = [%s, %s]" % (rate, span))
        t.done()
    assert not rig.log_errors(since=mark)


def check_nvidia_asked_only_awake(rig):
    """nvidia-smi, which wakes a card to ask it, is run only for a card
    that is awake, and one that may sleep again is asked once in ten
    seconds. What it said is on show at once."""
    asked = os.path.join(rig.dir, "nvidia-asked")
    stub = _program(rig, "nvidia-smi", 'echo "$@" >> "%s"\necho "Card 9000, 42, 55, 1024, 8192, 7, 1500, 7000, 88.5, [N/A]"' % asked)
    t = Tree(rig, "nvidia", "gpu")
    try:
        t.files(GPU, vendor="0x10de", boot_vga=0)
        t.write(GPU + "class", "0x030200")
        t.files(GPU + "power/", runtime_status="suspended", control="auto")
        os.symlink("/none/drivers/nvidia", t.path(GPU + "driver"))
        _open(rig, "gpu")
        rig.wait_probe("%s.plates[0]?.note ?? ''" % MONITOR, "Asleep. It is not read, as reading would wake it", 5)
        time.sleep(4)
        assert not os.path.exists(asked), "nvidia-smi was run for a card asleep"
        t.write(GPU + "power/runtime_status", "active")
        rig.wait_for(lambda: os.path.exists(asked), 10, what="nvidia-smi run for the card awake")
        # shown as soon as it is said, not at the next look at the card
        t.clock(1003)
        rig.wait_for(lambda: "CARD 9000" in rig.probe(MONITOR + ".asText()"), 10, what="what nvidia-smi said")
        got = plates(rig)
        want(got["CARD 9000 · 0000:03:00.0"], BUSY="42.0 %", MEMORY_BUSY="7.0 %", ITS_MEMORY="1.00 GiB of 8.00 GiB")
        want(got["CLOCKS"], CORE_CLOCK="1500 MHz")
        want(got["SENSORS AND LINK"], TEMPERATURE="55.0 °C", POWER="88.5 W")
        assert "FAN" not in got["SENSORS AND LINK"], got
        time.sleep(3)
        with open(asked) as f:
            assert len(f.readlines()) == 1, "asked again within ten seconds"
    finally:
        _shut(rig)
        os.remove(stub)
        t.done()
