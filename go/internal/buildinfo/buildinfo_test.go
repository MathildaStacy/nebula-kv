package buildinfo

import "testing"

func TestM0BuildIdentity(t *testing.T) {
	if got := ProjectName(); got != "NebulaKV" {
		t.Fatalf("ProjectName() = %q, want %q", got, "NebulaKV")
	}
	if got := Milestone(); got != "M0" {
		t.Fatalf("Milestone() = %q, want %q", got, "M0")
	}
}
