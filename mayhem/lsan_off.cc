// Disable LeakSanitizer at build time (ASan/UBSan stay on): leaks are not the class this fleet fuzzes for.
extern "C" int __lsan_is_turned_off() { return 1; }
