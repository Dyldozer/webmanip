; =============================================================================
;  TicketParser.ahk - reads the start time, stop time and tech id out of
;  free-typed ticket text. Used by ExcelExtractor.ahk (keep the files together).
;
;  Instead of one pattern per way of typing it, the text is read in steps:
;    1. Dates, phone numbers and MAC addresses are blanked out.
;    2. The tech id is found and blanked out, so it is never read as a time.
;    3. Every keyword (start, stop...) and everything that can be a time (15:30,
;       1530, 930, 4pm, 8) is listed in the order it appears.
;    4. The times are matched to the keywords, or to each other (15:30 - 4pm).
;    5. The times are written in one format.
;  Anything that had to be guessed, or is missing, is explained in "check".
; =============================================================================

; ---------------------------- SETTINGS ---------------------------------------

; How times are written: "24" = 15:30, "12" = 3:30 PM
TicketTimeFormat := "24"

; Digits in a normal tech id. Other lengths are only used right after the
; keyword ("tech 12"), and are marked in "check".
TechDigitsMin := 3
TechDigitsMax := 6

; Longest text allowed between a keyword and its value ("tech id: christian 1555")
MaxGap := 30

; Keywords, as regexes. A digit may touch them (start1530) but not a letter
; (restart, technical).
TechWords  := "tec[hk]?(?:nician)?s?"
StartWords := "(?:start(?:ed|ing|s)?|strt|began|begin|begun)(?:[ _-]?(?:time|tm)\b)?|time[ -]?in|clock(?:ed)?[ -]?in"
StopWords  := "(?:stop(?:ped|ping|s)?|stp|end(?:ed|ing|s)?|finish(?:ed)?)(?:[ _-]?(?:time|tm)\b)?|time[ -]?out|clock(?:ed)?[ -]?out"
; Only used when the words above give no time, and only right before or after one.
StartWords2 := "arrived|arrival|arrive|arr|on[ -]?site|checked[ -]?in|in"
StopWords2  := "completed?|completion|departed|departure|depart|left|off[ -]?site|checked[ -]?out|done|out"

; Words that may sit between a keyword and its time without making it doubtful
FillerWords := "time|times|date|at|was|is|of|the|job|work|on|from|about|around|approx|approximately|hrs|and|to"
; A plain number right after one of these is not a time
NotTimeBefore := "ticket|tkt|ext|port|unit|apt|room|rm|ste|suite|bldg|acct|account|order|wo|invoice|zip|pin|po|serial|sn|"
    . "phone|cell|tel|ph|call|called|call ?back|cb|channel|ch|vlan|model|node|lot|box"
; A plain number right before one of these is not a time
NotTimeAfter := "[kmg]b(?:ps)?|ft|feet|foot|db(?:mv?)?|min|mins|minutes?|days?|weeks?|[mg]hz|ms|mv|volts?|v|st|street|ave|rd|dr|x|times|of"
; Times after these are appointments, not work done
WindowWords := "window|appt|appointment|schedule|scheduled|eta|available"

; -----------------------------------------------------------------------------

; Returns {start, stop, tech, check}. All are text, "" when not found. The
; result is remembered, so the same text is only read once.
ParseTicket(text) {
    static cache := Map()
    if cache.Has(text)
        return cache[text]
    if (cache.Count > 200000)
        cache.Clear()
    return cache[text] := ReadTicket(text)
}

ReadTicket(text) {
    notes := []
    s := TicketMask(StrLower(RegExReplace(text, "[\s\x{A0}]+", " ")))
    tech := TicketTech(&s, notes)
    t := TicketTimes(s, notes)
    if (tech = "")                       ; "1562 tech": only if it was not used as a time
        tech := TicketTechBefore(s, t, notes)

    a := t.start, b := t.stop
    if (IsObject(a) && IsObject(b))
        SettleTimes(&am, &bm, a, b, notes)
    else {
        am := IsObject(a) ? a.min : "", bm := IsObject(b) ? b.min : ""
        for x in [a, b]
            if (IsObject(x) && !x.fixed && x.min < 420)
                notes.Push("am/pm not given")
    }
    if (am = "")
        notes.Push("no start")
    if (bm = "")
        notes.Push("no stop")
    if (tech = "")
        notes.Push("no tech id")
    check := ""
    for n in notes
        if !InStr("; " check "; ", "; " n "; ")
            check .= (check = "" ? "" : "; ") n
    return {start: TimeText(am), stop: TimeText(bm), tech: tech, check: check}
}

; Blanks out (with ~) numbers that are never a time or a tech id.
TicketMask(s) {
    static months := "(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?"
    static rxs := [
        "(?<![\da-f])(?:[\da-f]{2}[:-]){5}[\da-f]{2}(?![\da-f])",            ; MAC address
        "(?<![\da-f])(?:[\da-f]{4}\.){2}[\da-f]{4}(?![\da-f])",
        "(?<![\d.])\d{1,3}(?:\.\d{1,3}){3}(?![\d.])",                          ; IP address
        "(?<!\d)\d{4}[/-]\d{1,2}[/-]\d{1,2}(?:t(?=\d)|(?!\d))",                ; 2026-12-20
        "(?<![\d/:.-])\d{1,2}([/.-])\d{1,2}\1(?:\d{4}|\d{2})(?![\d:])",       ; 12/20/2026
        "(?<!\d)\(?\d{3}\)?[ .-]?\d{3}[ .-]\d{4}(?!\d)",                       ; phone number
        "(?<![a-z])" months " ?\d{1,2}(?:st|nd|rd|th)?(?![\d:])(?:,? ?20\d\d(?!\d))?",
        "(?<!\d)\d{1,2}(?:st|nd|rd|th)? ?" months "(?![a-z])(?:,? ?20\d\d(?!\d))?"
    ]
    for rx in rxs {
        pos := 1
        while RegExMatch(s, rx, &m, pos) {
            s := Blank(s, m.Pos, m.Len)
            pos := m.Pos + m.Len
        }
    }
    ; 12/20 - but not when it is the hours of a range (start/stop 8/4), so not
    ; right after a stop keyword unless a time follows it (stop 12/20 1530)
    pos := 1
    while RegExMatch(s, "(?<![\d/:.])(?:0?[1-9]|1[0-2])/(?:0?[1-9]|[12]\d|3[01])(?![\d/:]|\s?[ap]\.?m|[ap]\b)", &m, pos) {
        if (!RegExMatch(SubStr(s, 1, m.Pos - 1), "(?:" StopWords "|" StopWords2 ")[\s:=-]*(?:time|times)?[\s:=-]*$")
            || RegExMatch(SubStr(s, m.Pos + m.Len), "^[\s,:@-]*(?:at )?\d"))
            s := Blank(s, m.Pos, m.Len)
        pos := m.Pos + m.Len
    }
    return RegExReplace(s, "(?<![\d:.])(\d{1,2}) ([0-5]\d)(?=\s?[ap]\.?m\b)", "$1:$2")   ; 3 30 pm
}

Blank(s, pos, len) => SubStr(s, 1, pos - 1) Repeated("~", len) SubStr(s, pos + len)
Repeated(ch, n) => StrReplace(Format("{:" n "}", ""), " ", ch)

; ---------------------------- TECH ID ----------------------------------------

; Finds the tech id and blanks it out of s together with its keyword.
TicketTech(&s, notes) {
    static clock := "(?:(?:[01]?\d|2[0-3]):?[0-5]\d|\d{1,2} ?[ap]\.?m?\b)"
    static dash := "\s*(?:-+|\x{2013}|\x{2014}|to|til+|until|thru)\s*"
    static rx := "(?<![a-z])(?:" TechWords ")([ _-]?(?:id|no|num|number)(?:[ _-]?(?:no|num|number))?(?![a-z])|\s?#)?(?![a-z])"
        . "(\D{0," MaxGap "}?)(?<!\d)(\d+)"
    static workWords := "(?<![a-z])(?:" StartWords "|" StopWords "|" StartWords2 "|" StopWords2 ")(?![a-z])"
    static notAfter := "^(?:[:;]\d|\.\d|/\d{1,2}(?!\d)|\s?[ap]\.?m\b|[ap]\b|\s?(?:hrs?|hours?)\b|\s?(?:" NotTimeAfter ")\b)"
    best := "", bestScore := 0, seen := Map(), pos := 1
    while RegExMatch(s, rx, &m, pos) {
        pos := m.Pos + 3
        gap := m[2], n := m[3]
        rest := SubStr(s, m.Pos + m.Len)
        ; words between keyword and number: a name is fine, "called at" is not
        direct := !RegExMatch(gap, "[a-z]") || RegExMatch(gap, "^[\s:=#~.,-]*(?:is|was|id|no|num|number)?[\s:=#~.,-]*$")
        if (RegExMatch(rest, notAfter)
            || RegExMatch(gap, workWords)
            || (!direct && RegExMatch(gap, "(?<![a-z])(?:at|from|since|until|by|for|" NotTimeBefore ")\W*$")))
            continue
        usual := StrLen(n) >= TechDigitsMin && StrLen(n) <= TechDigitsMax
        if (!usual && !direct)
            continue
        ; "tech christian 1530 - 1630" is a time range, "tech 1562 - 1530 to 1630" is not
        if (!(m[1] != "" && direct) && RegExMatch(n, "^" clock "$")
            && RegExMatch(rest, "^" dash clock) && !RegExMatch(rest, "^" dash clock dash clock))
            continue
        seen[n] := true
        score := (usual ? 4 : 0) + (m[1] != "" ? 2 : 0) + (direct ? 1 : 0)
        if (score > bestScore || best = "")
            best := {id: n, pos: m.Pos, len: m.Len, usual: usual}, bestScore := score
    }
    if (best = "")
        return ""
    if !best.usual
        notes.Push("unusual tech id length")
    ; a second tech: "tech 1562 & 1563"
    rest := SubStr(s, best.pos + best.len)
    if (RegExMatch(rest, "^\s*(?:[&+]|and\b)\s*(\d{" TechDigitsMin "," TechDigitsMax "})(?![\d:])", &m)
        || RegExMatch(rest, "^\s*[,/]\s*(\d{" TechDigitsMin "," TechDigitsMax "})(?![\d:])", &m) && !RegExMatch(m[1], "^" clock "$")) {
        best.len += m.Len
        seen[m[1]] := true
    }
    if (seen.Count > 1)
        notes.Push("more than one tech id")
    s := Blank(s, best.pos, best.len)
    return best.id
}

; "1562 tech" / "1562 is the tech id"
TicketTechBefore(s, t, notes) {
    if !RegExMatch(s, "(?<![\d:/.#-])(\d{" TechDigitsMin "," TechDigitsMax "})\s*(?:-|is|is the)?\s*(?:" TechWords ")(?![a-z])", &m)
        return ""
    for x in [t.start, t.stop]
        if (IsObject(x) && m.Pos < x.end && m.Pos + StrLen(m[1]) > x.pos)
            return ""
    notes.Push("tech id was before the keyword")
    return m[1]
}

; ---------------------------- TIMES ------------------------------------------

; Every time in s, in order: {type: "T", pos, end, min, fixed, str}
;   min:   minutes after midnight as written
;   fixed: true when am/pm is certain (4pm, 15:30, 0930)
;   str:   3 = surely a time (15:30, 4pm), 2 = 1530 or 930, 1 = a bare hour (8) or 15.30
FindTimes(s) {
    static ap := "(?:\s?([ap])\.?\s?m\b\.?|([ap])(?![a-z]))?"
    static rx := "(?<!\d)(?<!\d[:.])(?:(\d{1,2})[:;] ?([0-5]\d)(?::[0-5]\d(?:\.\d+)?)?(?![\d:])"
        . "|(\d{1,2})([0-5]\d)(?![\d:]|\.\d)"
        . "|(\d{1,2})\.([0-5]\d)(?![\d:.])"
        . "|(\d{1,2})(?![\d:;]|\.\d))" ap
        . "|(?<![a-z])(noon|midnight)(?![a-z])"
    static allKeys := StartWords "|" StopWords "|" StartWords2 "|" StopWords2
    static touchBefore := "(?:" allKeys "|" FillerWords "|til+|until|thru|t)$"
    static touchAfter := "^(?:" allKeys "|to|til+|until|thru|and|hrs?|hours?|[ecmp][sd]?t|" TechWords ")(?![a-z])"
    out := [], pos := 1
    while RegExMatch(s, rx, &m, pos) {
        pos := m.Pos + m.Len
        if (m[10] != "") {
            out.Push({type: "T", pos: m.Pos, end: pos, min: m[10] = "noon" ? 720 : 0, fixed: true, str: 3})
            continue
        }
        half := m[8] m[9]
        h := m[1] m[3] m[5] m[7], mi := m[2] m[4] m[6]
        str := (m[1] != "") ? 3 : (m[3] != "") ? 2 : 1
        zero := SubStr(h, 1, 1) = "0" && str = 2     ; 0930 is 24-hour time
        h := Integer(h), mi := mi = "" ? 0 : Integer(mi)
        if (h > 23 || (half != "" && h = 0 && str = 1))
            continue
        before := SubStr(s, Max(1, m.Pos - 25), m.Pos - Max(1, m.Pos - 25))
        after := SubStr(s, pos, 20)
        if (str < 3) {
            if (RegExMatch(before, "[a-z]$") && !RegExMatch(before, touchBefore))
                continue                             ; part of a code: sn1530
            if (RegExMatch(before, "(?:[$#]|(?<![a-z])(?:" NotTimeBefore ")[\s:#.]*)$"))
                continue
            if (half = "") {
                if (RegExMatch(after, "^[a-z]") && !RegExMatch(after, touchAfter))
                    continue
                if (RegExMatch(after, "^(?:%|\s?(?:" NotTimeAfter ")(?![a-z]))"))
                    continue
                if (str = 1 && RegExMatch(after, "^\s?(?:hrs?|hours?|h)(?![a-z])"))
                    continue                         ; 2 hrs is how long, not when
            } else if (m[8] != "")
                str := 3                             ; 4pm, 4 pm (4p stays a weak one)
            else if (str = 2)
                str := 3
        }
        fixed := zero || h > 12 || h = 0
        if (half != "" && h <= 12 && h > 0) {
            h := Mod(h, 12) + (half = "p" ? 12 : 0)
            fixed := true
        }
        out.Push({type: "T", pos: m.Pos, end: pos, min: h * 60 + mi, fixed: fixed, str: str})
    }
    return out
}

; Every keyword in s: {type: "S" (start) or "E" (stop), tier: 1 or 2, bare, pos, end}
FindKeywords(s) {
    static rx := "(?<![a-z])(?:(" StartWords ")|(" StopWords ")|(" StartWords2 ")|(" StopWords2 "))(?![a-z])"
    out := [], pos := 1
    while RegExMatch(s, rx, &m, pos) {
        pos := m.Pos + m.Len
        out.Push({type: (m[1] m[3] != "") ? "S" : "E", tier: (m[1] m[2] != "") ? 1 : 2
            , bare: m[0] = "in" || m[0] = "out", pos: m.Pos, end: pos})
    }
    return out
}

; What the text between a and b looks like:
;   "range" 15:30 - 4pm, 1530 to 1550     "next" only spaces and commas
;   "and"   15:30 and 16:00                "filler" only FillerWords and punctuation
;   "words" other short text               ""      too far apart, or not related
GapKind(s, a, b) {
    static cache := Map()
    static dash := "^\s*(?:-+>?|=+>|>|\x{2013}|\x{2014}|/|\\|to|too|til+|until|thru|through)\s*(?:about|around|approx|at)?\s*$"
    static filler := "^(?:[\s:;=#@.,()*/|>_\x{2013}\x{2014}-]|\b(?:" FillerWords ")(?![a-z]))*$"
    raw := SubStr(s, a.end, b.pos - a.end)
    gap := RegExReplace(raw, "~+", " ")
    if cache.Has(gap)
        return cache[gap]
    if RegExMatch(gap, "^[\s,;|]*$")
        kind := "next"
    else if RegExMatch(gap, dash)
        kind := "range"
    else if RegExMatch(gap, "^\s*(?:and|&|\+)\s*$")
        kind := "and"
    else if RegExMatch(gap, filler)
        kind := "filler"
    else if (StrLen(gap) <= MaxGap && !RegExMatch(gap, "\d|[a-z]{2}[.!?]\s"))
        kind := "words"
    else
        kind := ""
    if (cache.Count > 50000)
        cache.Clear()
    return cache[gap] := kind
}

; Picks the start and stop time. Returns {start, stop}, each a time or "".
TicketTimes(s, notes) {
    times := FindTimes(s)
    if !times.Length
        return {start: "", stop: ""}
    keys := FindKeywords(s)

    ; keywords and times together, in the order they appear
    all := [], i := 1, j := 1
    while (i <= times.Length || j <= keys.Length)
        if (j > keys.Length || (i <= times.Length && times[i].pos < keys[j].pos))
            all.Push(times[i++])
        else
            all.Push(keys[j++])

    ; 1. start/stop 1530 to 1550
    Loop all.Length - 2 {
        a := all[A_Index], b := all[A_Index + 1], c := all[A_Index + 2]
        if !(a.type = "S" && b.type = "E" && c.type = "T")
            continue
        label := SubStr(s, a.end, b.pos - a.end)
        if !RegExMatch(label, "^\s*(?:[/\\&+,|-]|and|or|to|times?)*\s*$")
            continue
        if (GapKind(s, b, c) = "")
            continue
        if (all.Length >= A_Index + 3 && (d := all[A_Index + 3]).type = "T" && GapKind(s, c, d) != "") {
            if (c.str = 1 && d.str = 1)
                notes.Push("unclear time")
            return {start: c, stop: d}
        }
        if (Trim(label) != "" && c.str > 1
            && !(all.Length >= A_Index + 3 && all[A_Index + 3].type != "T")) {
            notes.Push("only one time after start/stop")
            return {start: c, stop: ""}
        }
    }

    ; 2. times next to their keywords; the weaker keywords only fill what is missing
    r := MatchKeywords(s, all, 1, notes)
    if (r.start = "" || r.stop = "") {
        weak := MatchKeywords(s, all, 2, notes)
        for side in ["start", "stop"] {
            other := side = "start" ? "stop" : "start"
            if (r.%side% = "" && IsObject(weak.%side%) && weak.%side% != r.%other%
                && !(weak.%side%Bare && r.%other% = "" && weak.%other% = ""))
                r.%side% := weak.%side%
        }
    }
    if (IsObject(r.start) && IsObject(r.stop))
        return {start: r.start, stop: r.stop}

    ; 3. a range: 15:30 - 4pm. With one time known, only the range it is part of.
    known := IsObject(r.start) ? r.start : r.stop
    best := "", bestScore := 0
    Loop times.Length - 1 {
        a := times[A_Index], b := times[A_Index + 1]
        kind := GapKind(s, a, b)
        if (IsObject(known)) {
            if ((kind = "range" || kind = "and")
                && (r.start = a || r.stop = b || (r.stop = a && r.start = "")))   ; "stop 1530 - 1630"
                return {start: a, stop: b}
            continue
        }
        if (kind != "range" && !(kind = "and" && a.str = 3 && b.str = 3))
            continue
        before := SubStr(s, Max(1, a.pos - 30), a.pos - Max(1, a.pos - 30))
        if IsWindow(before)
            continue
        labeled := RegExMatch(before, "(?<![a-z])(?:times?|hours|hrs|worked|work|job|from|between)[\s:=-]*$")
        score := a.str + b.str + (labeled ? 3 : 0)
        if (score >= 4 && score > bestScore)
            best := {start: a, stop: b, labeled: labeled}, bestScore := score
    }
    if IsObject(best) {
        if (!best.labeled && (best.start.str = 1 || best.stop.str = 1))
            notes.Push("unclear time")
        return {start: best.start, stop: best.stop}
    }

    ; 4. guesses, always marked
    sure := []
    for x in times
        if (x.str = 3 && !IsWindow(SubStr(s, Max(1, x.pos - 30), x.pos - Max(1, x.pos - 30))))
            sure.Push(x)
    if IsObject(r.start) {
        for k, x in all                              ; start 1530 1630
            if (x = r.start && k < all.Length && all[k + 1].type = "T" && all[k + 1].str > 1
                && GapKind(s, x, all[k + 1]) = "next") {
                notes.Push("stop is a guess")
                return {start: r.start, stop: all[k + 1]}
            }
    }
    if IsObject(known) {
        others := []
        for x in sure
            if (x != known && (x.pos > known.pos) = IsObject(r.start))
                others.Push(x)
        if (others.Length = 1) {
            notes.Push((IsObject(r.start) ? "stop" : "start") " is a guess")
            return IsObject(r.start) ? {start: known, stop: others[1]} : {start: others[1], stop: known}
        }
        return {start: r.start, stop: r.stop}
    }
    if (sure.Length = 2) {
        notes.Push("start and stop are guesses")
        return {start: sure[1], stop: sure[2]}
    }
    if (sure.Length)
        notes.Push(sure.Length " time" (sure.Length = 1 ? "" : "s") " without a keyword")
    return {start: "", stop: ""}
}

IsWindow(before) => RegExMatch(before, "(?<![a-z])(?:" WindowWords ")(?![a-z])[^.]*$")

; Matches keywords of one tier to the time after them (start 1530) or, when
; that finds fewer, to the time before them (1530 start 1630 stop).
MatchKeywords(s, all, tier, notes) {
    fwd := {start: "", stop: "", startBare: false, stopBare: false, n: 0, doubt: ""}
    bwd := {start: "", stop: "", startBare: false, stopBare: false, n: 0, doubt: ""}
    more := ""
    for k, key in all {
        if (key.type = "T" || key.tier != tier)
            continue
        side := key.type = "S" ? "start" : "stop"
        n := k + 1                                   ; "start on site 1530": look past the weaker keyword
        while (n <= all.Length && all[n].type = key.type && all[n].tier != key.tier)
            n++
        if (n <= all.Length && all[n].type = "T") {
            x := all[n]
            kind := GapKind(s, key, x)
            if (kind != "" && (kind != "words" || (tier = 1 && x.str > 1))
                && (tier = 1 || x.str > 1)) {
                if (fwd.%side% = "") {
                    fwd.%side% := x, fwd.%side%Bare := key.bare, fwd.n++
                    if (kind = "words" && x.str < 3)
                        fwd.doubt := side " has other words before it"
                    else if (x.str = 1)
                        fwd.doubt := "unclear time"
                } else if (fwd.%side%.min != x.min)
                    more := "more than one " side
            }
        }
        if (k > 1 && all[k - 1].type = "T" && all[k - 1].str > 1 && bwd.%side% = "") {
            kind := GapKind(s, all[k - 1], key)
            if (kind = "next" || kind = "range" || kind = "filler")
                bwd.%side% := all[k - 1], bwd.%side%Bare := key.bare, bwd.n++
        }
    }
    r := bwd.n > fwd.n ? bwd : fwd
    alt := bwd.n > fwd.n ? fwd : bwd
    for side in ["start", "stop"] {
        other := side = "start" ? "stop" : "start"
        if (r.%side% = "" && IsObject(alt.%side%) && alt.%side% != r.%other%)
            r.%side% := alt.%side%, r.%side%Bare := alt.%side%Bare
    }
    if (r = fwd && fwd.doubt != "")
        notes.Push(fwd.doubt)
    if (r = fwd && more != "")
        notes.Push(more)
    return r
}

; ---------------------------- TIME FORMAT ------------------------------------

; Settles am/pm when only one of the two times says it, by picking the
; shortest job: 3:30-4pm is 15:30-16:00, 11-1pm is 11:00-13:00.
SettleTimes(&am, &bm, a, b, notes) {
    aMins := a.fixed ? [a.min] : [a.min, Mod(a.min + 720, 1440)]
    bMins := b.fixed ? [b.min] : [b.min, Mod(b.min + 720, 1440)]
    am := a.min, bm := b.min, best := 9999
    if (!a.fixed && !b.fixed)
        aMins := [a.min]                                ; nothing says am or pm: start stays as typed
    for x in aMins
        for y in bMins {
            d := Mod(y - x + 1440, 1440)
            if (d < best)
                best := d, am := x, bm := y
        }
    if (!a.fixed && !b.fixed && a.min < 420)
        notes.Push("am/pm not given")
    if (best > 720)
        notes.Push("stop is before start or over 12 hours")
    else if (best = 0)
        notes.Push("start and stop are the same")
}

TimeText(min) {
    if (min = "")
        return ""
    h := min // 60, m := Mod(min, 60)
    if (TicketTimeFormat = "12")
        return Format("{}:{:02} {}", Mod(h + 11, 12) + 1, m, h < 12 ? "AM" : "PM")
    return Format("{:02}:{:02}", h, m)
}
