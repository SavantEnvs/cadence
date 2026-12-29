// Linked FIRST into every target so the binary's first DWARF CU is DWARF 3 (compiled with
// -gdwarf-3): the Go runtime's own CUs are DWARF 4+, which Mayhem triage cannot read.
int mayhem_dwarf_first_cu(void) { return 0; }
