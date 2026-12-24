package com.krishna.miniremote

/** What costs money, and from which tier up it's included. Everything else in the app is free. */
enum class Paid(val level: Int, val what: String) {
    TRACKPAD(1, "Trackpad control"),
    HOME_APPS(1, "Quick access on the Home page"),
    TOUCH(2, "Touch control"),
    THEMES(2, "Every theme"),
    ACCENTS(2, "Every accent colour"),
    BACKUP(5, "Backup & restore"),
}

/** The one-time unlocks: each includes the ones before it. [level] is roughly its price in dollars. */
enum class Tier(val level: Int, val label: String) {
    STARTER(1, "Basic"), PLUS(2, "Plus"), FULL(5, "Full");

    /** Everything this one opens. */
    val included: List<Paid> get() = Paid.entries.filter { it.level <= level }

    /** One short line, so every row on the unlock sheet is as tall as the next. [owned]: the level they have already. */
    fun brief(owned: Int): String = when (this) {
        STARTER -> "Trackpad and home page apps"
        PLUS -> if (owned == STARTER.level) "Adds Touch, themes, colours" else "Basic, Touch, themes, colours"
        FULL -> if (owned == PLUS.level) "Adds Backup & restore" else "Plus, and Backup & restore"
    }

    companion object { fun of(level: Int): Tier? = entries.firstOrNull { it.level == level } }
}

/**
 * The products in Play Console. Someone who already owns a tier pays only the difference to move
 * up, which needs a product of its own for each step.
 */
object Products {
    private class Step(val id: String, val from: Int, val to: Int)

    private val steps = listOf(
        Step("unlock_1", 0, 1), Step("unlock_2", 0, 2), Step("unlock_5", 0, 5),
        Step("upgrade_1_to_2", 1, 2), Step("upgrade_1_to_5", 1, 5), Step("upgrade_2_to_5", 2, 5),
    )

    val ids: List<String> = steps.map { it.id }

    /** What to buy to get from [level] to [tier]; null if it's already included. */
    fun toBuy(level: Int, tier: Tier): String? = steps.firstOrNull { it.from == level && it.to == tier.level }?.id

    /**
     * The level someone has with these [owned] products. An upgrade counts only on top of what it
     * upgrades, so a refunded $1 unlock doesn't leave the higher tier at the upgrade's price.
     */
    fun level(owned: Set<String>): Int {
        var l = 0
        // In list order: whole unlocks first, then upgrades from low to high.
        for (s in steps) if (s.id in owned && l >= s.from) l = maxOf(l, s.to)
        return l
    }
}
