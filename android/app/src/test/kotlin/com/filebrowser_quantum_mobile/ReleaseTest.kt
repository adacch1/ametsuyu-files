package com.filebrowser_quantum_mobile

import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import kotlin.concurrent.thread

/** The answer of GitHub about version 1.3.0 of 19 December 2026, without the fields that the app doesn't read. */
private const val ANSWER = """{
  "html_url": "https://github.com/adacch1/ametsuyu-files/releases/tag/v1.3.0", "tag_name": "v1.3.0", "name": "Ametsuyu Files 1.3.0", "draft": false, "prerelease": false,
  "assets": [
    {"name": "Ametsuyu-Files-arm64.apk.sha256", "state": "uploaded", "size": 91, "digest": "sha256:e1d71cf184899343e9204d90f885c75138cd824339355741ba7e0e720325f1f9",
     "browser_download_url": "https://github.com/adacch1/ametsuyu-files/releases/download/v1.3.0/Ametsuyu-Files-arm64.apk.sha256"},
    {"name": "Ametsuyu-Files-arm64.apk", "state": "uploaded", "size": 24598951, "digest": "sha256:0efde4e718d9eed3e7b37b3f3349831b14715053865b39f1a71bb0f87f8138b3",
     "browser_download_url": "https://github.com/adacch1/ametsuyu-files/releases/download/v1.3.0/Ametsuyu-Files-arm64.apk"}
  ],
  "body": "\n- Choose **Sign in with OpenCloud** to enter your password in your browser."
}"""

private const val APK = "Ametsuyu-Files-arm64.apk"

class ReleaseTest {
    @get:Rule
    val folder = TemporaryFolder()

    private val apk = ByteArray(200_000) { (it * 31).toByte() }
    private val seen = ConcurrentHashMap<String, String>()

    private val server = ServerSocket(0, 50, InetAddress.getLoopbackAddress())
    private val base = "http://${server.inetAddress.hostAddress}:${server.localPort}"

    init {
        thread(isDaemon = true) {
            while (!server.isClosed) runCatching { server.accept().use(::answer) }
        }
    }

    /** Plays GitHub: `/file` has the APK, `/moved` leads to it, and everything else is missing. */
    private fun answer(call: Socket) {
        val request = call.getInputStream().bufferedReader()
        val path = request.readLine().split(' ')[1]
        for (line in generateSequence(request::readLine).takeWhile { it.isNotEmpty() }) seen[line.substringBefore(':').lowercase()] = line.substringAfter(": ")
        val head = when (path) {
            "/file" -> "200 OK\r\nContent-Length: ${apk.size}"
            "/moved" -> "302 Found\r\nLocation: /file\r\nContent-Length: 0"
            else -> "404 Not Found\r\nContent-Length: 0"
        }
        val to = call.getOutputStream()
        to.write("HTTP/1.1 $head\r\nConnection: close\r\n\r\n".toByteArray())
        if (path == "/file") to.write(apk)
    }

    @After
    fun stop() = server.close()

    private fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun offer(path: String = "/file", size: Int = apk.size, sha256: String = sha256(apk)) = Release("1.1.0", "", base + path, size.toLong(), sha256)

    private val target get() = File(folder.root, "update/app.apk")

    @Test
    fun readsTheAnswerOfGitHub() {
        val release = release(ANSWER, APK)
        assertEquals("1.3.0", release.version)
        assertEquals("https://github.com/adacch1/ametsuyu-files/releases/download/v1.3.0/Ametsuyu-Files-arm64.apk", release.url)
        assertEquals(24_598_951L, release.size)
        assertEquals("0efde4e718d9eed3e7b37b3f3349831b14715053865b39f1a71bb0f87f8138b3", release.sha256)
        assertTrue(release.news, release.news.startsWith("\n- Choose **Sign in with OpenCloud**"))
    }

    @Test
    fun saysWhenGitHubSendsSomethingElse() {
        for (answer in listOf("", "<html>", "{}", "[]", """{"tag_name":"v2.0.0","assets":[]}""", ANSWER.replace("sha256:0efd", "md5:0efd"), ANSWER.replace("$APK\"", "Other.apk\"")))
            assertThrows(answer, IOException::class.java) { release(answer, APK) }
    }

    @Test
    fun comparesVersionsAsNumbers() {
        assertTrue(isNewer("1.10.0", "1.9.0"))
        assertTrue(isNewer("1.1.1", "1.1"))
        assertTrue(isNewer("2.0.0", "1.9.9"))
        assertFalse(isNewer("1.0.0", "1.0.0"))
        assertFalse(isNewer("1.1", "1.1.0"))
        assertFalse(isNewer("1.9.0", "1.10.0"))
        // A tag that is no version must not start an update.
        for (tag in listOf("", "nightly", "1.2.0-beta", "99999999999999999999.0")) assertFalse(tag, isNewer(tag, "1.0.0"))
    }

    @Test
    fun downloadsTheFile() {
        val parts = mutableListOf<Float>()
        offer().download(target) { parts += it }
        assertArrayEquals(apk, target.readBytes())
        assertEquals(1f, parts.last())
        assertEquals(parts.sorted(), parts)
    }

    @Test
    fun followsGitHubToItsFileServer() {
        // FilesApplication does this for the whole app.
        HttpURLConnection.setFollowRedirects(false)
        try {
            offer("/moved").download(target) {}
        } finally {
            HttpURLConnection.setFollowRedirects(true)
        }
        assertArrayEquals(apk, target.readBytes())
    }

    @Test
    fun tellsGitHubNothingAboutThePhone() {
        askGitHub("$base/file")
        assertEquals("Ametsuyu-Files", seen["user-agent"])
        assertEquals(emptySet<String>(), seen.keys - setOf("user-agent", "host", "accept", "connection"))
    }

    @Test
    fun namesTheErrorOfTheServer() {
        val download = assertThrows(IOException::class.java) { offer("/missing").download(target) {} }
        val question = assertThrows(IOException::class.java) { askGitHub("$base/missing") }
        for (e in listOf(download, question)) assertTrue(e.message, "404" in e.message!!)
    }

    @Test
    fun saysWhenGitHubIsOutOfReach() {
        server.close()
        for (e in listOf(assertThrows(IOException::class.java) { askGitHub("$base/file") }, assertThrows(IOException::class.java) { offer().download(target) {} }))
            assertTrue(e.message, "doesn't answer" in e.message!!)
    }

    @Test
    fun saysWhenGitHubBreaksOff() {
        // This server promises 10,000 bytes, sends 1,000, and hangs up.
        val server = ServerSocket(0, 0, InetAddress.getLoopbackAddress())
        thread(isDaemon = true) {
            while (!server.isClosed) runCatching {
                server.accept().use { call ->
                    call.getInputStream().bufferedReader().run { while (readLine().isNotEmpty()) Unit }
                    call.getOutputStream().write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2710\r\n".toByteArray() + apk.copyOf(1_000))
                }
            }
        }
        server.use {
            val url = "http://${it.inetAddress.hostAddress}:${it.localPort}/"
            for (e in listOf(assertThrows(IOException::class.java) { askGitHub(url) }, assertThrows(IOException::class.java) { Release("1.1.0", "", url, apk.size.toLong(), "").download(target) {} }))
                assertEquals("GitHub doesn't answer. Check the internet connection.", e.message)
        }
    }

    @Test
    fun stopsAFileThatNeverEnds() {
        assertThrows(IOException::class.java) { offer(size = 100_000).download(target) {} }
        assertTrue("${target.length()} bytes", target.length() <= 100_000)
    }

    @Test
    fun saysWhenThePhoneIsFull() {
        val huge = Release("1.1.0", "", "$base/file", Long.MAX_VALUE / 2, sha256(apk))
        val e = assertThrows(IOException::class.java) { huge.download(target) {} }
        assertTrue(e.message, "no room" in e.message!!)
        assertFalse(target.exists())
    }

    @Test
    fun stopsWhenTheOwnerCancels() {
        class Canceled : RuntimeException()
        assertThrows(Canceled::class.java) { offer().download(target) { throw Canceled() } }
    }

    @Test
    fun refusesEverythingButTheRightUpdate() {
        val file = File(folder.root, "app.apk").apply { writeBytes(apk) }
        val app = Identity("net.ametsuyu.files", 11, "new key", setOf("old key", "new key"))
        val update = Identity("net.ametsuyu.files", 12, "new key", setOf("new key"))
        fun check(itself: Identity? = update, of: Identity = app, release: Release = offer()) = release.refusal(file, itself, of)

        assertNull(check())
        // The key of the update can be younger than the one of the app.
        assertNull(check(update.copy(signer = "next key", signers = setOf("new key", "next key"))))

        assertTrue(check(release = offer(size = apk.size + 1))!!, "damaged" in check(release = offer(size = apk.size + 1))!!)
        assertTrue("damaged" in check(release = offer(sha256 = sha256(ByteArray(1))))!!)
        assertTrue("damaged" in check(null, release = offer(sha256 = sha256(ByteArray(1))))!!)
        assertTrue("newer version of Android" in check(null)!!)
        assertTrue("another app" in check(update.copy(name = "app.other"))!!)
        assertTrue("not newer" in check(update.copy(code = 11))!!)
        assertTrue("signing key" in check(update.copy(signer = "foreign key", signers = setOf("foreign key")))!!)
        // The app had this key once, but it changed it since then.
        assertTrue("signing key" in check(update.copy(signer = "old key", signers = setOf("old key")))!!)
    }
}
