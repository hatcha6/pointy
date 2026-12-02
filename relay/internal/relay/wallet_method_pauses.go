package relay

import (
	"sync"
	"time"
)

// walletMethodPause is how long a payment method Dafa said is switched off in
// the company's workspace stays out of the offered methods. When it ends the
// method is offered again: Dafa may have switched it on, and the next refusal
// puts it back out.
const walletMethodPause = 30 * time.Minute

// MethodPauses remembers, in this node's memory, which payment methods Dafa
// refused as not enabled for the workspace ("بوابة الدفع غير مفعلة لهذه
// المساحة"). Without it, the app kept offering Sadad and Masrafi Pay: from
// 2026-11-08 to 2026-11-30 thirteen customer payments were refused that way, the
// same customer trying the same method again and again. The nil pointer pauses
// nothing.
type MethodPauses struct {
	mu    sync.Mutex
	until map[string]time.Time
}

// NewMethodPauses pauses nothing yet.
func NewMethodPauses() *MethodPauses {
	return &MethodPauses{until: map[string]time.Time{}}
}

// pause takes method out of the offered methods until walletMethodPause from
// now. It reports whether the method was offered until now.
func (p *MethodPauses) pause(method string, now time.Time) bool {
	if p == nil || method == "" {
		return false
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	was := p.until[method].After(now)
	p.until[method] = now.Add(walletMethodPause)
	return !was
}

// paused reports whether method is out of the offered methods at now.
func (p *MethodPauses) paused(method string, now time.Time) bool {
	if p == nil {
		return false
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	until, ok := p.until[method]
	if !ok {
		return false
	}
	if !until.After(now) {
		delete(p.until, method)
		return false
	}
	return true
}
