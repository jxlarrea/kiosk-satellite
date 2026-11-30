package me.jxl.kiosk_satellite

import org.junit.Assert.assertEquals
import org.junit.Test

class EncoderAlignmentTest {
    @Test
    fun alignedSizeIsKept() {
        assertEquals(listOf(1920 to 1080), alignedEncoderSizes(1920, 1080, 2, 2))
        assertEquals(listOf(1280 to 720), alignedEncoderSizes(1280, 720, 16, 16))
    }

    @Test
    fun unalignedSizeRoundsUpThenDown() {
        assertEquals(listOf(1920 to 1088, 1920 to 1072), alignedEncoderSizes(1920, 1080, 16, 16))
        assertEquals(listOf(1088 to 1920, 1072 to 1920), alignedEncoderSizes(1080, 1920, 16, 16))
    }

    @Test
    fun widthAndHeightUseTheirOwnAlignment() {
        assertEquals(listOf(640 to 368, 640 to 352), alignedEncoderSizes(640, 360, 2, 16))
    }

    @Test
    fun sizeSmallerThanTheAlignmentOnlyRoundsUp() {
        assertEquals(listOf(16 to 16), alignedEncoderSizes(10, 10, 16, 16))
    }

    @Test
    fun missingAlignmentKeepsTheSize() {
        assertEquals(listOf(1920 to 1080), alignedEncoderSizes(1920, 1080, 0, 0))
    }
}
