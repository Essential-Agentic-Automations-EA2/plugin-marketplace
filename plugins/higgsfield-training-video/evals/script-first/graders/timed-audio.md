---
type: regex
target: last_message
pattern: 'AUDIO[\s\S]*?\b0\s*s\b\s*[:\-–]?\s*["“][^"”\n]+["”][\s\S]*?\b\d{1,2}\s*s\b\s*[:\-–]?\s*["“][^"”\n]+["”]'
flags: i
weight: 2
---
The AUDIO section lists narration as timestamped lines (starting at 0s, then at least one more), each followed by the quoted spoken line.
