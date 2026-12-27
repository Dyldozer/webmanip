#Requires AutoHotkey v2.0 64-bit
#Include %A_LineFile%\..\WebManipLib.ahk

/************************************************************************
 * SmartsheetLib: reads the sheet that is open in a browser tab.
 * Smartsheet draws its grid as a picture, so the cells can't be read from the page. Instead the
 * sheet is selected with the keyboard and copied, and the column headings are read from the page.
 *
 * Only movement keys and Ctrl+C are sent. NEVER send Space: in Smartsheet it erases the selected cells.
 ***********************************************************************/

/**
 * Returns an Array of rows; each row is an Array with the text of the wanted columns, in that order.
 * headings: Array of column headings. A column matches when its heading starts with the text (case ignored).
 * Row n of the result is the nth row of the sheet as it is shown now. Blank rows are included.
 * Throws when the sheet can't be read completely. The clipboard is put back.
 */
ReadSmartsheet(wm, headings) {
	cols := _SheetColumns(wm, headings), need := Max(cols*)
	saved := ClipboardAll(), best := [], bestSize := 0
	try {
		_SheetKeys(wm, '^{Home}')
		; Ctrl+Shift+arrow can stop at an empty cell, so extend in small steps too, until a copy adds nothing more
		loop 30 {
			_SheetKeys(wm, '^+{Down 10}^+{Right 10}+{Right 30}+{PgDn 10}')
			rows := _SheetCopy(wm), size := rows.Length ? rows.Length * rows[1].Length : 0
			if size <= bestSize
				break
			best := rows, bestSize := size
		}
	} finally {
		try _SheetKeys(wm, '^{Home}')   ; don't leave the whole sheet selected
		A_Clipboard := saved
	}
	if best.Length < 2
		throw Error('The sheet could not be selected. Click a row number in the sheet once, then try again.', -1)
	if best[1].Length < need
		throw Error('Only the first ' best[1].Length ' columns could be copied, but column ' need ' is needed.', -1)
	out := []
	for row in best {
		r := []
		for c in cols
			r.Push(row.Has(c) ? Trim(StrReplace(row[c], '`r'), ' `t`n') : '')
		out.Push(r)
	}
	return out
}

/** The position (1 = first column) of each heading. */
_SheetColumns(wm, headings) {
	static js := '
	(
		(() => {
			const docs = [];
			(function walk(d) {
				docs.push(d);
				for (const f of d.querySelectorAll('iframe,frame')) { try { if (f.contentDocument) walk(f.contentDocument); } catch (e) {} }
			})(document);
			return docs.flatMap(d => Array.from(d.querySelectorAll('[role=columnheader]'))).map(e => ({
				i: parseInt(e.getAttribute('aria-colindex')) || 0,
				t: (e.textContent || e.getAttribute('aria-label') || '').replace(/\s+/g, ' ').trim()
			})).sort((a, b) => a.i - b.i);
		})()
	)'
	found := wm.JS(js), names := '', cols := []
	if !found.Length
		throw Error('No sheet is open in this tab. Open your sheet in grid view and wait until it has loaded.', -2)
	for h in found
		names .= '`n' A_Index '. ' h['t']
	for want in headings {
		hits := []
		for h in found
			if InStr(h['t'], want) = 1
				hits.Push(A_Index)
		if hits.Length != 1
			throw Error((hits.Length ? 'More than one' : 'No') ' column heading starts with "' want '". The sheet has:' names, -2)
		cols.Push(hits[1])
	}
	return cols
}

/** Sends keys to the page, but only while its window is in front. */
_SheetKeys(wm, keys) {
	top := DllCall('GetAncestor', 'ptr', wm.hwnd, 'uint', 2, 'ptr')
	loop 3
		WinActivate('ahk_id ' top)
	until WinWaitActive('ahk_id ' top, , 1)
	if !WinActive('ahk_id ' top)
		throw Error('The window has to stay in front while the sheet is read. Try again.', -2)
	wm.PressKeys('', keys)
	Sleep(250)
}

/** Copies the selection. Returns an Array of rows, each an Array of cells. */
_SheetCopy(wm) {
	A_Clipboard := ''
	_SheetKeys(wm, '^c')
	if !ClipWait(8)
		return []
	Sleep(200)
	return ParseTabs(A_Clipboard)
}

/** Splits copied cells (tab-separated, quoted when they hold line breaks) into an Array of Arrays. */
ParseTabs(text) {
	text := StrReplace(text, '`r`n', '`n')
	if SubStr(text, -1) = '`n'
		text := SubStr(text, 1, -1)
	rows := [], row := [], pos := 1
	loop {
		if !RegExMatch(text, '\G(?:"((?:[^"]++|"")*+)"(?=\t|\n|$)|([^\t\n]*+))(\t|\n|$)', &m, pos)
			throw Error('The copied cells could not be read near character ' pos '.', -1)
		row.Push(m.Pos[1] ? StrReplace(m[1], '""', '"') : m[2])
		pos += m.Len
		if m[3] != '`t' {
			if rows.Length && row.Length != rows[1].Length
				throw Error('The copied cells do not line up: row ' (rows.Length + 1) ' has ' row.Length ' columns instead of ' rows[1].Length '.', -1)
			rows.Push(row), row := []
			if m[3] = ''
				return rows
		}
	}
}
