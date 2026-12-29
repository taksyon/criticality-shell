// assets/links/user.js
// The settings of the link window's Firefox profile (services/Links.qml),
// put into the profile each time its Firefox is started. Nothing here
// switches off a protection, the sandbox or an update: what is changed
// makes the profile quieter, stricter, or forgetful.

// Says whose profile this is, for an autoconfig (mozilla.cfg) or a script
// that runs in every profile and should leave this one alone.
user_pref("criticality.linkWindow", true);

// A new profile that opens on the link: no welcome, no "what's new", no
// terms page (the profile you use has shown you those), no question about
// the default browser, no tips over a page this small.
user_pref("browser.aboutwelcome.enabled", false);
user_pref("startup.homepage_welcome_url", "");
user_pref("startup.homepage_welcome_url.additional", "");
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("termsofuse.bypassNotification", true);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.newtabpage.activity-stream.asrouter.userprefs.cfr.addons", false);
user_pref("browser.newtabpage.activity-stream.asrouter.userprefs.cfr.features", false);

// Nothing is sent home, so there is nothing to ask about either.
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("app.shield.optoutstudies.enabled", false);

// Blank until the link is there, and after a crash or a power cut only the
// link asked for, not the ones from before.
user_pref("browser.startup.page", 0);
user_pref("browser.newtabpage.enabled", false);
user_pref("browser.sessionstore.resume_from_crash", false);

// Tracking protection "Strict", and https tried first for every address.
user_pref("browser.contentblocking.category", "strict");
user_pref("dom.security.https_first", true);

// Closed, it forgets: cookies, site data, history and the cache go. A link
// from anywhere so never meets a login left from another day. A site given
// an exception (Settings, Privacy, "Delete cookies and site data when
// Firefox is closed") keeps its own.
user_pref("privacy.sanitize.sanitizeOnShutdown", true);
user_pref("privacy.clearOnShutdown_v2.cookiesAndStorage", true);
user_pref("privacy.clearOnShutdown_v2.browsingHistoryAndDownloads", true);
user_pref("privacy.clearOnShutdown_v2.formdata", true);
user_pref("privacy.clearOnShutdown_v2.cache", true);

// The next link is a new tab in the same window, and the window shuts
// without a question.
user_pref("browser.link.open_newwindow", 3);
user_pref("browser.tabs.warnOnClose", false);
user_pref("browser.warnOnQuit", false);

// The slim frame (userChrome.css beside this).
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("browser.tabs.inTitlebar", 0);
user_pref("browser.uidensity", 1);
user_pref("browser.toolbars.bookmarks.visibility", "never");
user_pref("sidebar.verticalTabs", false);
