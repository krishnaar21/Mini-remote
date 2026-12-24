package com.krishna.miniremote

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TiersTest {
    private fun level(vararg ids: String) = Products.level(ids.toSet())

    @Test fun nothingOwnedIsFree() = assertEquals(0, level())

    @Test fun wholeUnlocks() {
        assertEquals(1, level("unlock_1")); assertEquals(2, level("unlock_2")); assertEquals(5, level("unlock_5"))
        assertEquals(5, level("unlock_1", "unlock_5"))
    }

    @Test fun upgradesOnTopOfWhatTheyUpgrade() {
        assertEquals(2, level("unlock_1", "upgrade_1_to_2"))
        assertEquals(5, level("unlock_1", "upgrade_1_to_5"))
        assertEquals(5, level("unlock_2", "upgrade_2_to_5"))
        assertEquals(5, level("unlock_1", "upgrade_1_to_2", "upgrade_2_to_5"))
    }

    @Test fun anUpgradeAloneUnlocksNothing() {
        assertEquals(0, level("upgrade_1_to_5"))
        assertEquals(1, level("unlock_1", "upgrade_2_to_5"))
    }

    @Test fun unknownProductsAreIgnored() = assertEquals(0, level("something_else"))

    @Test fun peoplePayTheDifference() {
        assertEquals("unlock_2", Products.toBuy(0, Tier.PLUS))
        assertEquals("upgrade_1_to_2", Products.toBuy(1, Tier.PLUS))
        assertEquals("upgrade_2_to_5", Products.toBuy(2, Tier.FULL))
        assertNull(Products.toBuy(2, Tier.STARTER)); assertNull(Products.toBuy(5, Tier.FULL))
    }

    @Test fun everyStepCanBeBought() {
        for (l in listOf(0, 1, 2)) for (t in Tier.entries) if (t.level > l) assert(Products.toBuy(l, t) != null)
    }

    @Test fun everyPaidThingBelongsToATier() = Paid.entries.forEach { assert(Tier.of(it.level) != null) }
}
