package dev.inkora.inkora

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class UpdateDownloadTest {
    @Test
    fun completedTransferCanBeReplayedAfterAnotherAttemptStarts() {
        val first = mapOf("transferId" to "first", "state" to "done", "version" to "2026.51.3")
        val second = mapOf("transferId" to "second", "state" to "downloading", "version" to "2026.51.3")
        val updates = mutableListOf<Map<String, Any?>>()
        val unsubscribe = UpdateDownload.listen { updates.add(it) }
        try {
            UpdateDownload.publish(first, finished = true)
            UpdateDownload.publish(second)
        } finally {
            unsubscribe()
        }

        assertEquals(first, UpdateDownload.stateFor("first"))
        assertEquals(second, UpdateDownload.stateFor("second"))
        assertNull(UpdateDownload.stateFor("unknown"))
        assertEquals(listOf(first, second), updates)
    }
}
