#Requires AutoHotkey v2.0 64-bit
#SingleInstance Force
#Include %A_ScriptDir%\WebManipLib.ahk
#Include *i %A_ScriptDir%\MyFunctions.ahk   ; functions exported from WebManipBuilder.ahk

/************************************************************************
 * Account Tool
 *   Left:   list loaded from an Excel file, with the selected row's full text in the boxes below it
 *   Middle: tabs, each holding its own browser
 *   Right:  buttons you set up in ButtonClicked() below
 *
 * Useful bits for your own code:
 *   app.Web['Remedy']            the Remedy browser (a WebManip, so .Click, .SetValue, .GetText ... work)
 *   app.Current                  the browser on the tab that is showing
 *   app.Fields['Account'].Value  read/write a box: Account, Devices, Comments
 *   app.List                     the ListView (app.List.Add(, account, devices, comments))
 *   LoadExcel(path)              load a workbook into the list
 *   app.ShowTab('AOS')           switch tab by name or number
 *   app.AddTab('Name ✕', url)    open a temporary tab; app.RemoveTab(wm) closes it
 *
 * Pop-ups (like sign-in windows) open in an extra "Pop-up ✕" tab and close by themselves
 * when the site is done with them. Right-click a pop-up tab to close it yourself.
 ***********************************************************************/

; ---- Tabs: name and start page (leave url '' for a blank page) ----
TABS := [
	{name: 'Remedy', url: ''},
	{name: 'AOS',    url: ''},
	{name: 'Sat',    url: ''},
	{name: 'Scope',  url: ''},
]

; ---- Excel file: the first sheet is read. Needs Excel installed. ----
EXCEL_FILE := ''                                          ; loaded at startup, e.g. 'C:\Data\accounts.xlsx'. '' = wait for the button
EXCEL_COLS := {account: 'C', devices: 'G', comments: 'H'} ; column letters
EXCEL_REQUIRED_COL := 'A'                                 ; a row is only added if this column has something in it
EXCEL_FIRST_ROW := 2                                      ; first row of data (row 1 = headings)

; ---- Button captions, top to bottom. Add or remove as you like. ----
BUTTONS := ['Button 1', 'Button 2', 'Button 3', 'Button 4', 'Button 5',
	'Button 6', 'Button 7', 'Button 8', 'Button 9', 'Button 10']

app := AccountApp(TABS, BUTTONS)

if EXCEL_FILE != ''
	LoadExcel(EXCEL_FILE)

; ---- The "Load Excel" button: choose a file, then load it. ----
ChooseExcel(*) {
	app.gui.Opt('+OwnDialogs')
	path := FileSelect(1, , 'Choose the Excel file', 'Excel files (*.xlsx; *.xlsm; *.xlsb; *.xls)')
	if path != ''
		LoadExcel(path)
}

; ---- Replaces the list with the rows of an Excel file. If it can't be read, the list is left as it was. ----
LoadExcel(path) {
	ToolTip('Loading ' path ' …')
	try rows := ReadExcelRows(path)
	catch as e {
		ToolTip()
		MsgBox('Could not load the Excel file:`n`n' e.Message, 'Account Tool', 'Icon!')
		return
	}
	lv := app.List
	lv.Opt('-Redraw')
	lv.Delete()
	for r in rows
		lv.Add(, r*)
	lv.Opt('+Redraw')
	RowSelected(0)
	ToolTip('Loaded ' rows.Length ' rows.')
	SetTimer(() => ToolTip(), -2000)
}

/** Reads the first sheet. Returns an Array of [account, devices, comments]; rows with nothing in EXCEL_REQUIRED_COL, or with all three blank, are skipped. */
ReadExcelRows(path) {
	if !FileExist(path)
		throw Error('File not found: ' path)
	try xl := ComObject('Excel.Application')
	catch
		throw Error('Excel is not installed on this computer.')
	try {
		xl.DisplayAlerts := false
		xl.AutomationSecurity := 3                 ; don't run the workbook's macros
		wb := xl.Workbooks.Open(path, 0, true)     ; read-only, works even if the file is open
		rows := SheetRows(xl, wb.Worksheets(1))
		wb.Close(false)
		return rows
	} finally
		xl.Quit()
}

SheetRows(xl, ws) {
	rows := [], used := ws.UsedRange
	last := used.Row + used.Rows.Count - 1
	if last < EXCEL_FIRST_ROW
		return rows
	cols := [EXCEL_COLS.account, EXCEL_COLS.devices, EXCEL_COLS.comments], data := []
	for c in cols   ; one read per column is much faster than cell by cell (the extra row keeps it an array)
		data.Push(ws.Range(c EXCEL_FIRST_ROW ':' c (last + 1)).Value2)
	req := ws.Range(EXCEL_REQUIRED_COL EXCEL_FIRST_ROW ':' EXCEL_REQUIRED_COL (last + 1)).Value2
	loop last - EXCEL_FIRST_ROW + 1 {
		n := A_Index - 1, r := []
		if Trim(CellText(xl, ws, EXCEL_REQUIRED_COL (EXCEL_FIRST_ROW + n), req[req.MinIndex(1) + n, req.MinIndex(2)]), ' `t`r`n') = ''
			continue
		for i, c in cols
			r.Push(CellText(xl, ws, c (EXCEL_FIRST_ROW + n), data[i][data[i].MinIndex(1) + n, data[i].MinIndex(2)]))
		if Trim(r[1] r[2] r[3], ' `t`r`n') != ''
			rows.Push(r)
	}
	return rows
}

; Numbers keep their cell format (leading zeros, dates), but long account numbers never turn into 1.23E+11.
CellText(xl, ws, cell, v) {
	if v is String
		return v
	if !(v is Number)   ; an error such as #N/A
		return ''
	fmt := ws.Range(cell).NumberFormat
	if fmt != 'General' && fmt != '@'
		return xl.WorksheetFunction.Text(v, fmt)
	return v = Round(v) ? Format('{:d}', Round(v)) : String(v)
}

; ---- Runs when you double-click a row. PLACEHOLDER: put your own code here. ----
RowDoubleClicked(row) {
	account := app.List.GetText(row, 1)
	ToolTip('Account number: ' account)
	SetTimer(() => ToolTip(), -2000)
}

; ---- What each button does. n = button number (1 = top). ----
ButtonClicked(n, *) {
	try {
		switch n {
		; case 1: app.Web['Remedy'].SetValue('#account', app.Fields['Account'].Value)
		; case 2: app.Web['Remedy'].Click('#search')
		; case 3: app.Fields['Comments'].Value := app.Web['AOS'].GetText('#notes')
		default:
			ToolTip('Button ' n ' is not set up yet.')
			SetTimer(() => ToolTip(), -1500)
		}
	} catch as e
		MsgBox('Button ' n ' stopped:`n`n' e.Message, 'Account Tool', 'Icon!')
}

; ---- Runs when the selected row changes. Fills the boxes; row 0 (nothing selected) empties them. ----
RowSelected(row) {
	for i, key in ['Account', 'Devices', 'Comments']
		app.Fields[key].Value := row ? app.List.GetText(row, i) : ''
}


class AccountApp {
	__New(tabs, buttons) {
		this.S := (n) => Round(n * A_ScreenDPI / 96)
		S := this.S
		g := this.gui := Gui('+Resize -DPIScale +MinSize' S(900) 'x' S(520), 'Account Tool')
		g.SetFont('s9', 'Segoe UI')
		g.OnEvent('Close', (*) => ExitApp())
		g.OnEvent('Size', (gui, minMax, w, h) => minMax != -1 && this.Layout(w, h))

		; left: load button + list + fields
		this.loadBtn := g.Add('Button', '', 'Load Excel…')
		this.loadBtn.OnEvent('Click', ChooseExcel)
		this.List := g.Add('ListView', 'Grid -Multi', ['Account number', 'Impacted devices', 'Comments'])
		this.List.ModifyCol(1, S(100)), this.List.ModifyCol(2, S(115)), this.List.ModifyCol(3, S(105))
		this.List.OnNotify(-101, ObjBindMethod(this, '_ListChanged'))   ; fires on click, arrow keys and code
		this.List.OnEvent('DoubleClick', (lv, row) => row && RowDoubleClicked(row))
		this.Fields := Map(), this.Fields.CaseSense := false
		this.labels := Map()
		; r1 / r5 = height in rows of text
		for f in [['Account', 'Account number', 'r1'], ['Devices', 'Impacted devices', 'r5 Multi WantReturn VScroll'],
				['Comments', 'Comments', 'r5 Multi WantReturn VScroll']] {
			this.labels[f[1]] := g.Add('Text', '', f[2])
			this.Fields[f[1]] := g.Add('Edit', f[3])
		}

		; middle: tabs (the browsers sit on top of the tab's page area)
		this.names := []
		for t in tabs
			this.names.Push(t.name)
		this.tab := g.Add('Tab3', '', this.names)
		this.tab.UseTab()
		this.tab.OnEvent('Change', (*) => this.ShowTab(this.tab.Value))
		this.tab.OnEvent('ContextMenu', ObjBindMethod(this, '_TabRightClick'))   ; right-click a pop-up tab to close it

		; address bar under the tabs; it always works on the tab that is showing
		this.navBack := g.Add('Button', '', '◀')
		this.navBack.OnEvent('Click', (*) => this.Current.Back())
		this.navFwd := g.Add('Button', '', '▶')
		this.navFwd.OnEvent('Click', (*) => this.Current.Forward())
		this.navReload := g.Add('Button', '', '⟳')
		this.navReload.OnEvent('Click', (*) => this.Current.Reload())
		this.urlBox := g.Add('Edit', '')
		this.navGo := g.Add('Button', 'Default', 'Go')   ; Default = Enter in the address box presses Go
		this.navGo.OnEvent('Click', (*) => this.GoUrl())

		; right: buttons
		this.buttons := []
		for i, cap in buttons {
			b := g.Add('Button', '', cap)
			b.OnEvent('Click', ButtonClicked.Bind(i))
			this.buttons.Push(b)
		}

		g.Show('w' S(1500) ' h' S(850))

		; one browser per tab (all share logins/cookies with the builder)
		this.Web := Map(), this.Web.CaseSense := false
		this.views := []
		for n, t in tabs {
			wm := WebManip(g.Hwnd, t.url != '' ? {url: t.url} : {})
			wm.OnNavigated := ObjBindMethod(this, '_UrlChanged', wm)
			wm.OnPopup := ObjBindMethod(this, '_AddPopup')
			this.Web[t.name] := wm
			this.views.Push(wm)
		}
		g.GetClientPos(, , &w, &h)
		this.Layout(w, h)
		this.ShowTab(1)
	}

	Current => this.views[this.tab.Value]

	_ListChanged(lv, p) {   ; LVN_ITEMCHANGED: call RowSelected when the selection changes (0 = nothing selected)
		off := A_PtrSize * 3
		newState := NumGet(p, off + 8, 'uint'), oldState := NumGet(p, off + 12, 'uint')
		if (newState ^ oldState) & 2   ; LVIS_SELECTED
			RowSelected(lv.GetNext())
	}

	ShowTab(which) {
		i := which
		if !IsInteger(which)
			for n, name in this.names
				if name = which
					i := n
		this.tab.Value := i
		for n, wm in this.views
			wm.ctrl.IsVisible := (n = i)
		this._UrlChanged(this.views[i])
	}

	; ---- temporary tabs: pop-ups (e.g. sign-in windows) and tabs opened from code.
	; They sit after the fixed tabs, close when the page closes itself, or on right-click.

	/** Opens a temporary tab and returns its browser. Close it with RemoveTab(). */
	AddTab(name := 'Tab ✕', url := '') {
		wm := WebManip(this.gui.Hwnd, {env: this.views[1].env, hidden: true})
		this._AddTemp(wm, name)
		if url != ''
			wm.Navigate(url, false)
		return wm
	}

	/** Closes a temporary tab. If it was showing, goes back to the tab you were on before. */
	RemoveTab(wm) {
		cur := this.Current, found := false
		for i, v in this.views
			if v = wm && i > this.Web.Count {
				this.views.RemoveAt(i), this.names.RemoveAt(i)
				this.tab.Delete(i)
				found := true
				break
			}
		wm.Close()
		if !found
			return
		target := cur = wm ? wm.returnTo : cur, back := 1
		for i, v in this.views
			if v = target
				back := i
		this.ShowTab(back)
	}

	_AddPopup(pop) => this._AddTemp(pop, 'Pop-up ✕')

	_AddTemp(wm, name) {
		wm.returnTo := this.Current
		wm.OnNavigated := ObjBindMethod(this, '_UrlChanged', wm)
		wm.OnPopup := ObjBindMethod(this, '_AddPopup')
		wm.OnClosed := ObjBindMethod(this, 'RemoveTab')
		this.views.Push(wm), this.names.Push(name)
		this.tab.Add([name])
		if this.HasOwnProp('webRect')
			wm.SetBounds(this.webRect*)
		this.ShowTab(this.views.Length)
	}

	_TabRightClick(tab, item, isRightClick, x, y) {
		tab.GetPos(&tx, &ty)
		ht := Buffer(12, 0), NumPut('int', x - tx, 'int', y - ty, ht)
		i := SendMessage(0x130D, 0, ht, tab) + 1   ; TCM_HITTEST: which tab was clicked
		if i > this.Web.Count && i <= this.views.Length   ; temporary tabs come after the fixed ones
			this.RemoveTab(this.views[i])
	}

	GoUrl() {
		; Enter pressed in the account number field also lands here: ignore it
		try if (f := this.gui.FocusedCtrl) && f.Type = 'Edit' && f != this.urlBox
			return
		url := Trim(this.urlBox.Value)
		if url != ''
			try this.Current.Navigate(url, false)
			catch as e
				MsgBox('Could not open that address:`n`n' e.Message, 'Account Tool', 'Icon!')
	}

	_UrlChanged(wm) {   ; a tab's page changed: update the address box if that tab is showing
		if !wm.closed && wm = this.Current {
			url := wm.Url
			this.urlBox.Value := url = 'about:blank' ? '' : url
		}
	}

	Layout(w, h) {
		S := this.S, m := S(8), leftW := S(340), rightW := S(130)

		; left: the fields keep their height (1 and 5 rows) at the bottom, the list gets the rest
		lblH := S(17), gap := S(6), y := h - m
		for key in ['Comments', 'Devices', 'Account'] {   ; bottom to top
			this.Fields[key].GetPos(, , , &eh)
			y -= eh, this.Fields[key].Move(m, y, leftW)
			y -= lblH, this.labels[key].Move(m, y, leftW, lblH)
			y -= gap
		}
		this.loadBtn.Move(m, m, leftW, S(28))
		ly := m + S(28) + gap
		this.List.Move(m, ly, leftW, y - ly)

		; right buttons
		bx := w - m - rightW, by := m, bh := S(30)
		for b in this.buttons
			b.Move(bx, by, rightW, bh), by += bh + gap

		; middle tabs
		; the tab control is only the strip of tab headers; the browser fills the space below it
		tx := m + leftW + m, tw := bx - m - tx
		rc := Buffer(16), NumPut('int', 0, 'int', 0, 'int', tw, 'int', S(200), rc)
		SendMessage(0x1328, 0, rc, this.tab)   ; TCM_ADJUSTRECT: how tall the header strip is
		stripH := NumGet(rc, 4, 'int')
		this.tab.Move(tx, m, tw, stripH)
		ny := m + stripH + S(4), nh := S(26), nb := S(32), goW := S(44)
		this.navBack.Move(tx, ny, nb, nh)
		this.navFwd.Move(tx + nb + S(2), ny, nb, nh)
		this.navReload.Move(tx + 2 * (nb + S(2)), ny, nb, nh)
		ux := tx + 3 * (nb + S(2)) + S(4)
		this.urlBox.Move(ux, ny + S(1), tw - (ux - tx) - goW - S(4), nh - S(2))
		this.navGo.Move(tx + tw - goW, ny, goW, nh)
		wy := ny + nh + S(4)
		this.webRect := [tx, wy, tw, h - m - wy]
		if this.HasOwnProp('views')
			for wm in this.views
				wm.SetBounds(this.webRect*)

		; repaint the whole window and every control so nothing is left half-drawn
		; RDW_INVALIDATE | RDW_ERASE | RDW_ALLCHILDREN | RDW_UPDATENOW
		DllCall('RedrawWindow', 'ptr', this.gui.Hwnd, 'ptr', 0, 'ptr', 0, 'uint', 0x1 | 0x4 | 0x80 | 0x100)
	}
}
