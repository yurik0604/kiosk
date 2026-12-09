# ── LLRP Toolkit (org.llrp:ltkjava) ──────────────────────────────────────────
# LTK builds LLRP message/parameter classes reflectively from names embedded in
# its XML definitions, so R8 must not rename or strip them. It also references
# Apache Xerces / full org.w3c.dom.* APIs that are not present on Android's
# stripped-down XML stack; those references are unreachable at runtime, so we
# only need to silence the warnings (rules below match build/app/outputs/mapping/
# release/missing_rules.txt).
-keep class org.llrp.** { *; }
-dontwarn org.llrp.**

# JDOM (transitive via LTK) references java.rmi, absent on Android.
-dontwarn org.jdom.**
-dontwarn java.rmi.**

-dontwarn org.apache.xerces.**
-dontwarn org.w3c.dom.events.DocumentEvent
-dontwarn org.w3c.dom.events.Event
-dontwarn org.w3c.dom.events.EventException
-dontwarn org.w3c.dom.events.EventListener
-dontwarn org.w3c.dom.events.EventTarget
-dontwarn org.w3c.dom.events.MutationEvent
-dontwarn org.w3c.dom.ranges.DocumentRange
-dontwarn org.w3c.dom.ranges.Range
-dontwarn org.w3c.dom.traversal.DocumentTraversal
-dontwarn org.w3c.dom.traversal.NodeIterator

# ── Synqpay Driver (com.synqpay:sqp-driver-android) ───────────────────────────
# The native library calls back into Java by name over JNI (the callback
# interfaces, the enums it builds by name, the handle field), and the AAR ships
# no consumer rules — keep the whole package as is.
-keep class com.synqpay.driver.** { *; }
-keep interface com.synqpay.driver.** { *; }
