-- Every number the plugin uses, in one place. Times are in seconds.
return {
    -- The same as "version" in plugin.json.
    version = "0.3.0",

    -- true while developing on Jagex's test worlds: the website then shows the XP
    -- as a test and leaves it out of all totals. Set to false for a release.
    testWorld = true,

    -- Training stops counting as active time this long after the last XP.
    idleAfter = 5 * 60,

    -- XP that arrives later than this starts a new session.
    newSessionAfter = 30 * 60,

    -- How often a session that changed is saved on this computer, and sent when linked.
    saveEvery = 30,
    sendEvery = 30,

    -- How often the website hears that this character is still playing.
    -- It shows the character as offline after 150 seconds without a word.
    heartbeatEvery = 60,

    -- Waiting time after a failed send. It doubles each time, up to the maximum.
    retryFirst = 60,
    retryMax = 15 * 60,

    -- A request without any answer is given up after this.
    requestTimeout = 60,

    -- Finished sessions kept on this computer until they are sent.
    maxSaved = 50,

    -- An XP rate says nothing in the first minute.
    rateAfter = 60,

    -- The most skills the panel can show. In a small window fewer fit.
    skillRows = 12,
}
