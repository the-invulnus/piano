# Native methods are bound by name from com.nocturne.piano.audio.NativePianoEngine.
-keepclasseswithmembernames class com.nocturne.piano.audio.NativePianoEngine {
    native <methods>;
}
