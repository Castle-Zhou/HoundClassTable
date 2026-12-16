package com.houndclasstable.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Test

class GridTimelineTest {

    private val regular = listOf(
        TimelineInterval(510, 555),   // p1 08:30–09:15
        TimelineInterval(560, 605),   // p2 09:20–10:05
        TimelineInterval(620, 665),   // p3 10:20–11:05
        TimelineInterval(670, 715),   // p4 11:10–11:55
        TimelineInterval(870, 915),   // p5 14:30–15:15
        TimelineInterval(920, 965),   // p6 15:20–16:05
        TimelineInterval(980, 1025),  // p7 16:20–17:05
        TimelineInterval(1030, 1075), // p8 17:10–17:55
        TimelineInterval(1170, 1215), // p9 19:30–20:15
        TimelineInterval(1220, 1265), // p10 20:20–21:05
        TimelineInterval(1270, 1315), // p11 21:10–21:55
    )

    @Test
    fun `regular compresses all breaks`() {
        val timeline = GridTimeline(regular, emptyList())
        assertEquals(11, timeline.segments.size)
        assertEquals(11 * 76f, timeline.totalHeight, 0.01f)
        val p5 = timeline.placement(870, 915)
        assertNotNull(p5)
        assertEquals(304f, p5!!.top, 0.01f)
        assertEquals(76f, p5.height, 0.01f)
    }

    @Test
    fun `custom evening period creates extra row`() {
        val timeline = GridTimeline(regular, listOf(TimelineInterval(745, 790)))
        assertEquals(12, timeline.segments.size)
        assertEquals(12 * 76f, timeline.totalHeight, 0.01f)
        assertEquals(228f, timeline.placement(670, 715)!!.top, 0.01f)
        assertEquals(304f, timeline.placement(745, 790)!!.top, 0.01f)
        assertEquals(380f, timeline.placement(870, 915)!!.top, 0.01f)
    }

    @Test
    fun `user example cuts atomic segments and spans periods`() {
        val base = listOf(
            TimelineInterval(540, 590),
            TimelineInterval(600, 650),
            TimelineInterval(660, 710),
        )
        val others = listOf(
            TimelineInterval(540, 690),
            TimelineInterval(720, 810),
        )
        val timeline = GridTimeline(base, others)

        assertEquals(
            listOf(540 to 590, 600 to 650, 660 to 690, 690 to 710, 720 to 810),
            timeline.segments.map { it.start to it.end },
        )
        val scale = 76f / 45f
        val expectedTotal = 50 * scale * 2 + 30 * scale + 40 + 90 * scale
        assertEquals(expectedTotal, timeline.totalHeight, 0.01f)

        val longPeriod = timeline.placement(540, 690)!!
        assertEquals(0f, longPeriod.top, 0.01f)
        assertEquals(50 * scale * 2 + 30 * scale, longPeriod.height, 0.01f)

        val p3 = timeline.placement(660, 710)!!
        assertEquals(50 * scale * 2, p3.top, 0.01f)
        assertEquals(30 * scale + 40, p3.height, 0.01f)

        val p2 = timeline.placement(720, 810)!!
        assertEquals(90 * scale, p2.height, 0.01f)
    }

    @Test
    fun `trailing overlap becomes extra row`() {
        val timeline = GridTimeline(
            base = listOf(TimelineInterval(0, 45)),
            others = listOf(TimelineInterval(30, 60)),
        )
        assertEquals(
            listOf(0 to 30, 30 to 45, 45 to 60),
            timeline.segments.map { it.start to it.end },
        )
        val extended = timeline.placement(30, 60)!!
        assertEquals(30 * 76f / 45f, extended.top, 0.01f)
        assertEquals(80f, extended.height, 0.01f)
    }

    @Test
    fun `short class keeps minimum height`() {
        val timeline = GridTimeline(listOf(TimelineInterval(0, 10)), emptyList())
        assertEquals(40f, timeline.segments.first().height, 0.01f)
    }
}
