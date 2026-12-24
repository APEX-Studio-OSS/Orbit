package com.orbit.apex

/** Only these owner-approved, fixed destinations can leave the application. */
internal object OrbitDestinations {
    val allowed = mapOf(
        "studio" to "https://apexstudiooss.com/",
        "privacy" to "https://apexstudiooss.com/store/orbit/privacy/",
        "support" to "https://apexstudiooss.com/store/orbit/support/",
        "terms" to "https://apexstudiooss.com/store/orbit/terms/",
    )
}
