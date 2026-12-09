package control

import "testing"

func TestRecipientFingerprint(t *testing.T) {
	a := RecipientFingerprint(map[string]string{"player_id": " 12345 ", "zone": "Ab"})
	b := RecipientFingerprint(map[string]string{"zone": "ab", "player_id": "12345"})
	if a == "" || a != b || len(a) != 24 {
		t.Fatalf("same account, different prints: %q %q", a, b)
	}
	if c := RecipientFingerprint(map[string]string{"player_id": "12346", "zone": "ab"}); c == a {
		t.Fatal("different accounts, same print")
	}
	if RecipientFingerprint(nil) != "" || RecipientFingerprint(map[string]string{"x": " "}) != "" {
		t.Fatal("no account must print nothing")
	}
}
