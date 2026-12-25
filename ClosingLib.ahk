#Requires AutoHotkey v2.0 64-bit

/************************************************************************
 * ClosingLib: MAC address and code functions for Closing Tool.
 * Same behavior as in ExcelRowEditor.ahk (Ahk-projects).
 ***********************************************************************/

MacSeparator := ''         ; how ticked MACs are written: ':' '-' or '' (none)

; 02:5E:10:AF:33:C8, 02-5E-10-AF-33-C8, 025E.10AF.33C8 or 025E10AF33C8
MacRx := '(?<![0-9A-Fa-f])(?<![0-9A-Fa-f][:.-])(?:(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}'
	. '|(?:[0-9A-Fa-f]{4}\.){2}[0-9A-Fa-f]{4}|[0-9A-Fa-f]{12})(?![:.-]?[0-9A-Fa-f])'

; ---------------------------------------------------------------- MAC addresses

/** The 12 hex digits of a MAC in any format, for comparing. */
MacKey(mac) => StrUpper(RegExReplace(mac, '[^0-9A-Fa-f]'))

FormatMac(mac) => RegExReplace(MacKey(mac), '(..)(?!$)', '$1' MacSeparator)

/** Every different MAC in the text, in order: {key, mac, context}. */
FindMacs(text) {
	out := [], seen := Map(), pos := 1
	while RegExMatch(text, MacRx, &m, pos) {
		pos := m.Pos + m.Len
		key := MacKey(m[0])
		if seen.Has(key)
			continue
		seen[key] := true
		start := Max(1, m.Pos - 35)
		before := SubStr(text, start, m.Pos - start)
		after := SubStr(text, pos, 35)
		if start > 1                          ; cut at whole words
			before := '...' RegExReplace(before, '^\S*\s+')
		if pos + 35 <= StrLen(text)
			after := RegExReplace(after, '\s+\S*$') '...'
		out.Push({key: key, mac: FormatMac(key), context: Trim(RegExReplace(before '[MAC]' after, '\s+', ' '))})
	}
	return out
}

HasMac(text, key) {
	for found in FindMacs(text)
		if found.key = key
			return true
	return false
}

AddMac(text, key) => HasMac(text, key) ? text : AppendLine(text, FormatMac(key))

AppendLine(text, line) {
	text := RTrim(text, ' `t`r`n')
	return text (text = '' ? '' : '`n') line
}

/** Takes a MAC out in whatever format it is written, with the comma or line it leaves behind. */
RemoveMac(text, key) {
	out := ''
	for line in StrSplit(text, '`n', '`r') {
		pos := 1, hit := false
		while RegExMatch(line, MacRx, &m, pos) {
			if MacKey(m[0]) = key {
				line := SubStr(line, 1, m.Pos - 1) SubStr(line, m.Pos + m.Len)
				pos := m.Pos, hit := true
			} else
				pos := m.Pos + m.Len
		}
		if hit {
			line := RegExReplace(line, '[,;]\s*(?=[,;]|$)')
			line := Trim(RegExReplace(line, '^\s*[,;]\s*'))
			if line = ''
				continue
		}
		out .= line '`n'
	}
	return SubStr(out, 1, -1)
}

; ---------------------------------------------------------------- codes

/** The codes in a text (one per line, or separated by commas or semicolons) as the keys of a Map that ignores case. */
CodesIn(text) {
	out := Map(), out.CaseSense := false
	for part in StrSplit(text, ['`n', ',', ';'], ' `t`r')
		if part != ''
			out[part] := true
	return out
}

/** Takes a code out, with the comma or line it leaves behind. */
RemoveCode(text, code) {
	out := ''
	for line in StrSplit(text, '`n', '`r') {
		line := RegExReplace(line, 'i)(?:^|[,;])\s*\Q' code '\E\s*(?=[,;]|$)', , &hits)
		if hits {
			line := Trim(RegExReplace(line, '^\s*[,;]\s*'))
			if line = ''
				continue
		}
		out .= line '`n'
	}
	return SubStr(out, 1, -1)
}

/** True when every word of the search is in the code or its description. */
CodeMatches(search, code, description) {
	for word in StrSplit(search, ' ')
		if word != '' && !InStr(code ' ' description, word)
			return false
	return true
}
