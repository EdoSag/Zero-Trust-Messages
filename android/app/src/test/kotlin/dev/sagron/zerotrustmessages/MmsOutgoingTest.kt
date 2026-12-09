package dev.sagron.zerotrustmessages

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MmsOutgoingTest {
    @Test
    fun aNameKeepsItsPlainLettersAndItsEnding() {
        assertEquals("beach-day_1.mp4", MmsOutgoing.safeName("beach-day_1.mp4", "video/mp4"))
    }

    @Test
    fun otherLettersBecomeUnderscores() {
        assertEquals("my_holiday.pdf", MmsOutgoing.safeName("my holiday.pdf", "application/pdf"))
    }

    @Test
    fun aNameWithNoPlainLettersGetsOneFromItsKind() {
        assertEquals("video.mp4", MmsOutgoing.safeName("סרטון.mp4", "video/mp4"))
        assertEquals("file.pdf", MmsOutgoing.safeName("", "application/pdf"))
        assertEquals("file.bin", MmsOutgoing.safeName("", "application/zip"))
    }

    @Test
    fun aMissingEndingComesFromTheKind() {
        assertEquals("clip.3gp", MmsOutgoing.safeName("clip", "video/3gpp"))
    }

    @Test
    fun aLongNameIsCutToFortyWithItsEnding() {
        val name = MmsOutgoing.safeName("a".repeat(90) + ".mp4", "video/mp4")
        assertEquals(40, name.length)
        assertTrue(name.endsWith(".mp4"))
    }

    @Test
    fun theLayoutSheetNamesEachFileByItsKind() {
        val sheet = MmsOutgoing.smil(
            listOf(
                Pair("image/jpeg", "image.jpg"),
                Pair("video/mp4", "clip.mp4"),
                Pair("audio/amr", "voice.amr"),
                Pair("application/pdf", "bill.pdf"),
            ),
            withWords = true,
        )
        assertTrue(sheet.contains("<img src=\"image.jpg\" region=\"Image\"/>"))
        assertTrue(sheet.contains("<video src=\"clip.mp4\" region=\"Image\"/>"))
        assertTrue(sheet.contains("<audio src=\"voice.amr\"/>"))
        assertTrue(sheet.contains("<ref src=\"bill.pdf\"/>"))
        assertTrue(sheet.contains("<text src=\"text.txt\" region=\"Text\"/>"))
    }

    @Test
    fun theWordsOfAMessageAreToldFromAnAttachedTextFile() {
        assertTrue(MmsStore.isWords(null, null, null))
        assertTrue(MmsStore.isWords(null, null, "text.txt"))
        assertTrue(MmsStore.isWords("text_0.txt", null, null))
        assertTrue(MmsStore.isWords(null, null, "text000001.txt"))
        assertTrue(!MmsStore.isWords("notes.txt", null, "notes.txt"))
        assertTrue(!MmsStore.isWords(null, "shopping list.txt", null))
    }

    @Test
    fun fewSecondsOfVideoFitAPictureMessage() {
        // 300 KB at the lowest quality worth sending: about half a minute.
        val seconds = VideoShrink.longest(300 * 1024 - 8 * 1024)
        assertTrue(seconds in 20..40)
    }

    @Test
    fun anAttachedFileNeverTakesTheNameOfTheWordsOrTheLayout() {
        assertEquals(
            listOf("file-text.txt", "file-smil.xml", "notes.txt", "file-text_0.txt"),
            MmsOutgoing.partNames(listOf("text.txt", "smil.xml", "notes.txt", "text_0.txt"))
        )
    }

    @Test
    fun twoFilesNeverCarryTheSameName() {
        assertEquals(
            listOf("a.pdf", "1-A.pdf", "2-a.pdf"),
            MmsOutgoing.partNames(listOf("a.pdf", "A.pdf", "a.pdf"))
        )
    }
}
