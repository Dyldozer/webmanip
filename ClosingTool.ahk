#Requires AutoHotkey v2.0 64-bit
#SingleInstance Force
#Include %A_LineFile%\..\WebManipLib.ahk
#Include %A_LineFile%\..\TicketLib.ahk        ; gather data, HTTP
#Include %A_LineFile%\..\TicketParser.ahk     ; reads start, stop and tech ID from the ticket text
#Include %A_LineFile%\..\ClosingLib.ahk       ; MAC address and code functions
#Include %A_LineFile%\..\SmartsheetLib.ahk    ; reads the sheet open in the Smartsheet tab
#Include *i %A_LineFile%\..\MyFunctions.ahk   ; functions exported from WebManipBuilder.ahk

/************************************************************************
 * Closing Tool
 *   Left:   rows of an Excel file or Smartsheet with checkboxes; below it the selected row's ticket details
 *   Middle: tabs, each holding its own browser
 *   Right:  buttons you set up in ButtonClicked() below
 *
 * What you change in the boxes is remembered per row until the tool closes or another
 * file is opened. The Excel file or Smartsheet itself is never changed.
 *
 * Useful bits for your own code:
 *   app.Checked()                every ticked row, as an Array of rows (see below)
 *   app.Selected                 the row showing in the boxes, '' if none
 *   app.SelectRow(12)            show Excel row 12 in the boxes; returns that row
 *   row.Row, .Account, .Details, .Start, .Stop, .TechID, .MacsAdd, .MacsRemove, .Codes
 *   CodesIn(row.Codes)           the codes one by one:  for code in CodesIn(row.Codes)
 *   app.Fields['Account'].Value  read/write a box; the names are the same as above
 *   app.Web['Remedy']            the Remedy browser (a WebManip, so .Click, .SetValue, .GetText ... work)
 *   app.Current                  the browser on the tab that is showing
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
EXCEL_COLS := {account: 'C', devices: 'G', details: 'H'}  ; column letters; devices and details share one box
EXCEL_FIRST_ROW := 2                                      ; first row of data (row 1 = headings)

; ---- Smartsheet: the "Load Smartsheet" button reads the sheet that is open in the Smartsheet tab. ----
; To open your sheet right away, put  SMARTSHEET_URL := 'address of your sheet'  in Codes.ahk (stays out of git).
SMARTSHEET_URL := 'https://app.smartsheet.com'
SMARTSHEET_COLS := ['Account Number', 'Impacted Device', 'Additional Details']   ; how the column headings start

; ---- The "Open in ACSR" button runs this script with the account number as its argument. ----
ACSR_SCRIPT := A_ScriptDir '\OpenInACSR.ahk'

; ---- Codes: 'description', 'code'. PLACEHOLDER. ----
; Put your real codes in a file named Codes.ahk next to this one, so they stay out of git:
;	CodeMap := Map(
;		'Description of code 1', 'CODE1',
;		'Description of code 2', 'CODE2',
;	)
; Every description must be different, and a code can't contain a comma or semicolon.
CodeMap := Map(
	'Description of code 1', 'CODE1',
	'Description of code 2', 'CODE2',
	'Description of code 3', 'CODE3',
)
#Include *i %A_LineFile%\..\Codes.ahk

; ---- Button captions, top to bottom. Add or remove as you like. ----
BUTTONS := ['Button 1', 'Button 2', 'Button 3', 'Button 4', 'Button 5',
	'Button 6', 'Button 7', 'Button 8', 'Button 9', 'Button 10']

TABS.Push({name: 'Smartsheet', url: SMARTSHEET_URL})
app := ClosingApp(TABS, BUTTONS)

; ---- What each button does. n = button number (1 = top). ----
ButtonClicked(n, *) {
	try {
		switch n {
		; case 1: GatherData(app)   ; settings are in TicketLib.ahk
		; case 2:
		;	for row in app.Checked() {
		;		app.Web['Remedy'].SetValue('#account', row.Account)
		;		app.Web['Remedy'].SetValue('#start', row.Start)
		;	}
		default:
			ShowTip('Button ' n ' is not set up yet.', 1500)
		}
	} catch as e
		MsgBox('Button ' n ' stopped:`n`n' e.Message, 'Closing Tool', 'Icon!')
}

/** Runs ACSR_SCRIPT with an account number (it arrives there as A_Args[1]). */
OpenInACSR(account) {
	account := Trim(StrReplace(account, '"'))
	if account = ''
		return ShowTip('There is no account number to open.', 2000)
	try {
		if !FileExist(ACSR_SCRIPT)
			throw Error('File not found: ' ACSR_SCRIPT)
		Run('"' A_AhkPath '" "' ACSR_SCRIPT '" "' account '"')
	} catch as e
		MsgBox('Could not open ACSR:`n`n' e.Message, 'Closing Tool', 'Icon!')
}

/** The "Close job in ACSR" button. row = the row showing in the boxes. PLACEHOLDER: only shows what would be sent. */
CloseJobInACSR(row) {
	if !row
		return ShowTip('Select a row first.', 2000)
	ShowTip('Start time: ' row.Start '`nStop time: ' row.Stop '`nTech ID: ' row.TechID
		'`nClosing codes: ' StrReplace(row.Codes, '`n', ', '), 5000)
}

/** Shows a tooltip at the mouse and hides it after ms. */
ShowTip(text, ms) {
	static hide := () => ToolTip()   ; one timer, so a new tooltip restarts the countdown
	ToolTip(text)
	SetTimer(hide, -ms)
}


; ======================================================================
; Reading the Excel file
; ======================================================================

/** Reads the first sheet. Returns an Array of TicketRow; rows where all three columns are blank are skipped. */
ReadExcelRows(path) {
	if !FileExist(path)
		throw Error('File not found: ' path)
	try xl := ComObject('Excel.Application')
	catch
		throw Error('Excel is not installed on this computer.')
	try {
		xl.DisplayAlerts := false
		xl.AutomationSecurity := 3                 ; don't run the workbook's macros
		; read-only, works even if the file is open; the dummy passwords make a protected file fail instead of hang
		wb := xl.Workbooks.Open(path, 0, true, , '-', '-', true)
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
	cols := []
	for letter in [EXCEL_COLS.account, EXCEL_COLS.devices, EXCEL_COLS.details] {
		; one read per column is much faster than cell by cell (the extra row keeps it an array)
		rng := ws.Range(letter EXCEL_FIRST_ROW ':' letter (last + 1))
		data := rng.Value2, fmt := rng.NumberFormat   ; fmt is only text when the whole column has the same format
		cols.Push({letter: letter, data: data, r0: data.MinIndex(1), c0: data.MinIndex(2), fmt: fmt is String ? fmt : ''})
	}
	loop last - EXCEL_FIRST_ROW + 1 {
		n := A_Index - 1, t := []
		for c in cols
			t.Push(CellText(xl, ws, c, EXCEL_FIRST_ROW + n, c.data[c.r0 + n, c.c0]))
		if t[1] t[2] t[3] != ''
			rows.Push(TicketRow(EXCEL_FIRST_ROW + n, StrReplace(t[1], '`n', ' ')
				, t[2] (t[2] != '' && t[3] != '' ? '`n' : '') t[3]))
	}
	return rows
}

; Numbers keep their cell format (leading zeros, dates), but long account numbers never turn into 1.23E+11.
CellText(xl, ws, col, row, v) {
	if v is String
		return Trim(StrReplace(StrReplace(v, '`r`n', '`n'), '`r', '`n'), ' `t`n')
	if !(v is Number)   ; an error such as #N/A
		return ''
	fmt := col.fmt != '' ? col.fmt : ws.Range(col.letter row).NumberFormat
	if fmt != 'General' && fmt != '@'
		try return xl.WorksheetFunction.Text(v, fmt)
	return v = Floor(v) ? Format('{:d}', Integer(v)) : String(v)
}

/** Turns the rows of a Smartsheet into TicketRows. The row ID is the row's place in the sheet as shown. */
SmartsheetRows(sheet) {
	rows := [], accounts := 0, good := 0
	for r in sheet {
		if r[1] != ''
			accounts++, good += RegExMatch(r[1], '\d{4}') > 0
		if r[1] r[2] r[3] != ''
			rows.Push(TicketRow(A_Index, StrReplace(r[1], '`n', ' '), r[2] (r[2] != '' && r[3] != '' ? '`n' : '') r[3]))
	}
	if good * 2 < accounts   ; a wrong column would put wrong data in every row
		throw Error('Most values in the account number column are not numbers, so the columns do not seem to line up. Nothing was loaded.')
	return rows
}

/** One row of the Excel file, with everything the boxes show for it. */
class TicketRow {
	Start := '', Stop := '', TechID := '', Note := ''
	MacsAdd := '', MacsRemove := '', Codes := ''
	Ticked := false, Edited := false, parsed := false

	__New(row, account, details) {
		this.Row := row, this.Account := account, this.Details := details
	}

	/** Fills start, stop and tech ID from the text, the first time the row is needed. Returns the row. */
	Parse() {
		if !this.parsed {
			t := ParseTicket(this.Details)
			this.Start := t.start, this.Stop := t.stop, this.TechID := t.tech, this.Note := t.check
			this.parsed := true
		}
		return this
	}
}


class ClosingApp {
	__New(tabs, buttons) {
		this.S := (n) => Round(n * A_ScreenDPI / 96)
		S := this.S
		this.rows := []       ; every row of the file
		this.shown := []      ; the rows in the list, same order
		this.Selected := '', this.found := [], this.shownCodes := []
		g := this.gui := Gui('+Resize -DPIScale +MinSize' S(1000) 'x' S(720), 'Closing Tool')
		g.SetFont('s9', 'Segoe UI')
		g.OnEvent('Close', (*) => ExitApp())
		g.OnEvent('Size', (gui, minMax, w, h) => minMax != -1 && this.Layout(w, h))
		this._BuildLeft(g)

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

		MonitorGetWorkArea(, , &top, , &bottom)
		g.Show('w' S(1500) ' h' Max(S(720), Min(S(900), bottom - top - S(40))))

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

	_BuildLeft(g) {
		S := this.S
		; the list, and the file and row range next to it
		this.List := g.Add('ListView', 'Checked Grid -Multi NoSort NoSortHdr', ['Account number', 'Row ID'])
		this.selTimer := ObjBindMethod(this, '_SyncSelection')
		this.List.OnNotify(-101, (*) => SetTimer(this.selTimer, -1))   ; LVN_ITEMCHANGED: click, arrow keys and code
		this.openBtn := g.Add('Button', '', 'Open Excel')
		this.openBtn.OnEvent('Click', (*) => this.ChooseExcel())
		this.sheetBtn := g.Add('Button', '', 'Load Smartsheet')
		this.sheetBtn.OnEvent('Click', (*) => this.LoadSmartsheet())
		this.startLbl := g.Add('Text', '', 'Start row')
		this.stopLbl := g.Add('Text', '', 'Stop row')
		this.startRow := g.Add('Edit', 'Number')
		this.stopRow := g.Add('Edit', 'Number')
		this.updateBtn := g.Add('Button', '', 'Update')
		this.updateBtn.OnEvent('Click', (*) => this.UpdateRange())
		this.fileText := g.Add('Text', '+0x80', 'No file open.')   ; 0x80 = show & as it is

		; the boxes; their names are also the properties of a TicketRow
		this.Fields := Map(), this.Fields.CaseSense := false
		this.labels := Map()
		multi := 'Multi WantReturn VScroll'
		for f in [['Account', 'Account number', ''], ['Details', 'Impacted devices and additional details', multi],
				['Start', 'Start time', ''], ['Stop', 'Stop time', ''], ['TechID', 'Tech ID', ''],
				['MacsAdd', 'MACs to add (tick to fill)', multi], ['MacsRemove', 'MACs to remove (tick to fill)', multi],
				['Codes', 'Selected codes', multi]] {
			this.labels[f[1]] := g.Add('Text', '', f[2])
			this.Fields[f[1]] := g.Add('Edit', f[3])
			this.Fields[f[1]].OnEvent('Change', ObjBindMethod(this, '_BoxChanged', f[1]))
		}
		this.acsrBtn := g.Add('Button', '', 'Open in ACSR')
		this.acsrBtn.OnEvent('Click', (*) => OpenInACSR(this.Fields['Account'].Value))
		this.closeBtn := g.Add('Button', '', 'Close job in ACSR')
		this.closeBtn.OnEvent('Click', (*) => (this._Store(), CloseJobInACSR(this.Selected)))
		this.note := g.Add('Text', 'cB45309 +0x4080')   ; what the parser guessed or missed; long text ends in ...

		; the MACs in the details, once under each box
		this.macLists := Map()
		for key in ['MacsAdd', 'MacsRemove'] {
			lv := this.macLists[key] := g.Add('ListView', 'Checked Grid -Multi NoSort NoSortHdr', ['MAC address', 'Text around it'])
			lv.ModifyCol(1, S(135)), lv.ModifyCol(2, S(320))
			lv.OnEvent('ItemCheck', ObjBindMethod(this, '_MacTicked', key))
		}
		this.macTimer := ObjBindMethod(this, '_ListMacs')

		; codes
		this.codeLbl := g.Add('Text', '', 'Codes (tick to add)')
		this.codeSearch := g.Add('Edit')
		SendMessage(0x1501, 1, StrPtr('Search code or description'), this.codeSearch)   ; EM_SETCUEBANNER
		this.codeSearch.OnEvent('Change', (*) => this._ListCodes())
		this.codeList := g.Add('ListView', 'Checked Grid -Multi NoSort NoSortHdr', ['Code', 'Description'])
		this.codeList.ModifyCol(1, S(90))
		this.codeList.OnEvent('ItemCheck', ObjBindMethod(this, '_CodeTicked'))
		this._ListCodes()
	}

	; ---- the Excel file and the list

	/** The "Open Excel" button: choose a file, then load it. */
	ChooseExcel() {
		this.gui.Opt('+OwnDialogs')
		path := FileSelect(1, , 'Choose the Excel file', 'Excel files (*.xlsx; *.xlsm; *.xlsb; *.xls)')
		if path != '' && this._MayReplace()
			this.LoadExcel(path)
	}

	/** Asks before a new list replaces changes made in the boxes. */
	_MayReplace() {
		this._Store()
		this.gui.Opt('+OwnDialogs')
		for row in this.rows
			if row.Edited
				return MsgBox('Loading a new list forgets the changes you made in the boxes. Continue?', 'Closing Tool', 'YesNo Icon?') = 'Yes'
		return true
	}

	/** The "Load Smartsheet" button: loads the sheet open in the Smartsheet tab. If it can't be read, the list is left as it was. */
	LoadSmartsheet() {
		this.ShowTab('Smartsheet')
		if !this._MayReplace()
			return
		this.sheetBtn.Enabled := false
		ToolTip("Reading the sheet… don't use the keyboard or mouse.")
		try {
			rows := SmartsheetRows(ReadSmartsheet(this.Web['Smartsheet'], SMARTSHEET_COLS))
			this.LoadRows(rows, 'Smartsheet')
			this.List.Focus()
		} catch as e
			err := e.Message
		ToolTip()
		this.sheetBtn.Enabled := true
		if IsSet(err)
			MsgBox('Could not load the Smartsheet:`n`n' err, 'Closing Tool', 'Icon!')
	}

	/** Loads a workbook into the list. If it can't be read, the list is left as it was. */
	LoadExcel(path) {
		ToolTip('Loading ' path ' …')
		try rows := ReadExcelRows(path)
		catch as e {
			ToolTip()
			this.gui.Opt('+OwnDialogs')
			MsgBox('Could not load the Excel file:`n`n' e.Message, 'Closing Tool', 'Icon!')
			return
		}
		ToolTip()
		SplitPath(path, &name)
		this.LoadRows(rows, name)
	}

	/** Replaces the list with an Array of TicketRow. */
	LoadRows(rows, name := '') {
		this.rows := rows, this.fileName := name
		this.startRow.Value := rows.Length ? rows[1].Row : ''
		this.stopRow.Value := rows.Length ? rows[rows.Length].Row : ''
		this._FillList(rows)
	}

	/** The "Update" button: lists only the rows from Start row to Stop row. Ticks and changes are kept. */
	UpdateRange() {
		if !this.rows.Length
			return ShowTip('Load a list first.', 2000)
		lo := this.rows[1].Row, hi := this.rows[this.rows.Length].Row
		first := this.startRow.Value = '' ? lo : Integer(this.startRow.Value)
		last := this.stopRow.Value = '' ? hi : Integer(this.stopRow.Value)
		if first > last || first > hi || last < lo {
			this.gui.Opt('+OwnDialogs')
			MsgBox('There are no rows from ' first ' to ' last '.`nThis list has data in rows ' lo ' to ' hi '.', 'Closing Tool', 'Icon!')
			return
		}
		this.startRow.Value := first, this.stopRow.Value := last
		this._Store(), this._SaveTicks()
		rows := []
		for row in this.rows
			if row.Row >= first && row.Row <= last
				rows.Push(row)
		this._FillList(rows)
	}

	_FillList(rows) {
		was := Critical('On')   ; no list events halfway through
		keep := this.Selected, pick := 1
		this.Selected := '', this.shown := rows
		lv := this.List
		lv.Opt('-Redraw')
		lv.Delete()
		for i, row in rows {
			lv.Add(row.Ticked ? 'Check' : '', row.Account, row.Row)
			if row = keep
				pick := i
		}
		lv.Opt('+Redraw')
		this._FitColumns()
		if rows.Length
			lv.Modify(pick, 'Select Focus Vis')
		this._Show(rows.Length ? rows[pick] : '')
		this.fileText.Value := this.fileName '`n' rows.Length ' of ' this.rows.Length ' rows listed'
		Critical(was)
	}

	/** Every ticked row, top to bottom. */
	Checked() {
		this._Store(), this._SaveTicks()
		out := []
		for row in this.shown
			if row.Ticked
				out.Push(row.Parse())
		return out
	}

	/** Shows an Excel row in the boxes and returns it. It must be in the list. */
	SelectRow(excelRow) {
		for i, row in this.shown
			if row.Row = excelRow {
				this.List.Modify(i, 'Select Focus Vis')
				this._SyncSelection()
				return row
			}
		throw ValueError('Row ' excelRow ' is not in the list.', -1)
	}

	_SaveTicks() {
		for row in this.shown
			row.Ticked := false
		i := 0
		while i := this.List.GetNext(i, 'Checked')
			this.shown[i].Ticked := true
	}

	_SyncSelection() {   ; shows the selected row, if it isn't showing already
		i := this.List.GetNext()
		row := i ? this.shown[i] : ''
		if row != this.Selected {
			this._Store()
			this._Show(row)
		}
	}

	; ---- the boxes

	_Show(row) {   ; fills the boxes; '' empties them
		was := Critical('On')   ; no box events halfway through
		if row
			row.Parse()
		this.Selected := row
		for key, ctl in this.Fields
			ctl.Value := row ? row.%key% : ''
		this.note.Value := row && row.Note != '' ? 'Check: ' row.Note : ''
		this._ListMacs()
		this._SyncCodes()
		Critical(was)
	}

	_Store() {   ; remembers what is in the boxes
		if !(row := this.Selected)
			return
		for key, ctl in this.Fields {
			v := ctl.Value
			if v == row.%key%
				continue
			row.%key% := v, row.Edited := true
			if key = 'Account'
				for i, r in this.shown
					if r = row
						this.List.Modify(i, , v)
		}
	}

	_BoxChanged(key, *) {
		this._Store()
		switch key {
		case 'Details': SetTimer(this.macTimer, -300)   ; wait for a pause in the typing
		case 'MacsAdd', 'MacsRemove': this._SyncMacs()
		case 'Codes': this._SyncCodes()
		}
	}

	_IsTicked(lv, i) => lv.GetNext(i - 1, 'Checked') = i

	; ---- MAC lists

	_ListMacs() {
		was := Critical('On')
		SetTimer(this.macTimer, 0)
		this.found := FindMacs(this.Fields['Details'].Value)
		for key, lv in this.macLists {
			lv.Opt('-Redraw')
			lv.Delete()
			for m in this.found
				lv.Add(HasMac(this.Fields[key].Value, m.key) ? 'Check' : '', m.mac, m.context)
			lv.Opt('+Redraw')
		}
		Critical(was)
	}

	_SyncMacs() {   ; ticks the MACs that are in the boxes
		was := Critical('On')
		for key, lv in this.macLists
			for i, m in this.found
				if (want := HasMac(this.Fields[key].Value, m.key)) != this._IsTicked(lv, i)
					lv.Modify(i, want ? 'Check' : '-Check')
		Critical(was)
	}

	_MacTicked(key, lv, i, *) {   ; puts the MAC in the box or takes it out
		if i < 1 || i > this.found.Length
			return
		mac := this.found[i].key, box := this.Fields[key], ticked := this._IsTicked(lv, i)
		if ticked = HasMac(box.Value, mac)
			return
		box.Value := ticked ? AddMac(box.Value, mac) : RemoveMac(box.Value, mac)
		other := this.Fields[key = 'MacsAdd' ? 'MacsRemove' : 'MacsAdd']
		if ticked && HasMac(other.Value, mac)   ; a MAC is added or removed, not both
			other.Value := RemoveMac(other.Value, mac)
		this._Store()
		this._SyncMacs()
	}

	; ---- codes

	_ListCodes() {   ; lists the codes that match the search box
		was := Critical('On')
		lv := this.codeList, inBox := CodesIn(this.Fields['Codes'].Value)
		this.shownCodes := []
		lv.Opt('-Redraw')
		lv.Delete()
		for description, code in CodeMap
			if CodeMatches(this.codeSearch.Value, code, description) {
				this.shownCodes.Push(String(code))
				lv.Add(inBox.Has(String(code)) ? 'Check' : '', code, description)
			}
		lv.Opt('+Redraw')
		Critical(was)
	}

	_SyncCodes() {   ; ticks the codes that are in the box
		was := Critical('On')
		inBox := CodesIn(this.Fields['Codes'].Value)
		for i, code in this.shownCodes
			if inBox.Has(code) != this._IsTicked(this.codeList, i)
				this.codeList.Modify(i, inBox.Has(code) ? 'Check' : '-Check')
		Critical(was)
	}

	_CodeTicked(lv, i, *) {   ; puts the code in the box or takes it out
		if i < 1 || i > this.shownCodes.Length
			return
		code := this.shownCodes[i], box := this.Fields['Codes'], ticked := this._IsTicked(lv, i)
		if ticked = CodesIn(box.Value).Has(code)
			return
		box.Value := ticked ? AppendLine(box.Value, code) : RemoveCode(box.Value, code)
		this._Store()
	}

	; ---- the tabs

	Current => this.views[this.tab.Value]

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
		; Enter pressed anywhere else also lands here: in the row boxes it means Update, otherwise ignore it
		f := this.gui.FocusedCtrl
		if f = this.startRow || f = this.stopRow
			return this.UpdateRange()
		if f && f != this.urlBox && f != this.navGo
			return
		url := Trim(this.urlBox.Value)
		if url != ''
			try this.Current.Navigate(url, false)
			catch as e
				MsgBox('Could not open that address:`n`n' e.Message, 'Closing Tool', 'Icon!')
	}

	_UrlChanged(wm) {   ; a tab's page changed: update the address box if that tab is showing
		if !wm.closed && wm = this.Current {
			url := wm.Url
			this.urlBox.Value := url = 'about:blank' ? '' : url
		}
	}

	_FitColumns() {   ; the account column gets what the row ID and the scroll bar leave
		rc := Buffer(16), idW := this.S.Call(60)
		DllCall('GetClientRect', 'ptr', this.List.Hwnd, 'ptr', rc)
		this.List.ModifyCol(2, idW ' Integer')
		this.List.ModifyCol(1, NumGet(rc, 8, 'int') - idW)
	}

	Layout(w, h) {
		S := this.S, m := S(8), leftW := S(480), rightW := S(130), gap := S(6), bh := S(30)

		this._LayoutLeft(m, leftW, h)

		; right buttons
		bx := w - m - rightW, by := m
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

	_LayoutLeft(x, w, h) {
		S := this.S, m := S(8), gap := S(6), lblH := S(17), eh := S(23)
		put := (key, x, y, w, h) => (this.labels[key].Move(x, y, w, lblH), this.Fields[key].Move(x, y + lblH, w, h))

		; top quarter: list, with the file and row range to the right of it
		topH := h // 4 - m, sideW := S(210), listW := w - sideW - gap
		this.List.Move(x, m, listW, topH)
		this._FitColumns()
		sx := x + listW + gap, numW := S(60), y := m
		halfW := (sideW - gap) // 2
		this.openBtn.Move(sx, y, halfW, S(28)), this.sheetBtn.Move(sx + halfW + gap, y, halfW, S(28)), y += S(28) + gap
		this.startLbl.Move(sx, y, numW, lblH), this.stopLbl.Move(sx + numW + gap, y, numW, lblH), y += lblH
		this.startRow.Move(sx, y, numW, eh), this.stopRow.Move(sx + numW + gap, y, numW, eh)
		bx := sx + 2 * (numW + gap)
		this.updateBtn.Move(bx, y - S(1), sx + sideW - bx, eh + S(2)), y += eh + gap
		this.fileText.Move(sx, y, sideW, m + topH - y)

		; the rest has fixed heights, except the details, the MAC lists and the codes list, which share what is left
		y := m + topH + gap
		macH := S(46), btnH := S(28)
		free := h - m - y - 6 * lblH - 3 * eh - macH - 3 * gap - S(12)
		detH := Round(free * 0.36), macListH := Round(free * 0.28), codeH := free - detH - macListH

		acsrW := S(110)
		put('Account', x, y, w - acsrW - gap, eh)
		this.acsrBtn.Move(x + w - acsrW, y + lblH - S(1), acsrW, eh + S(2)), y += lblH + eh + gap
		put('Details', x, y, w, detH), y += lblH + detH + gap
		third := (w - 2 * gap) // 3
		for i, key in ['Start', 'Stop', 'TechID']
			put(key, x + (i - 1) * (third + gap), y, third, eh)
		y += lblH + eh + S(2)
		this.note.Move(x, y, w, lblH), y += lblH + S(2)
		half := (w - gap) // 2
		for i, key in ['MacsAdd', 'MacsRemove'] {
			px := x + (i - 1) * (half + gap)
			put(key, px, y, half, macH)
			this.macLists[key].Move(px, y + lblH + macH + S(4), half, macListH)
		}
		y += lblH + macH + S(4) + macListH + gap
		codeW := Round(w * 0.64), boxX := x + codeW + gap
		this.codeLbl.Move(x, y, codeW, lblH)
		this.codeSearch.Move(x, y + lblH, codeW, eh)
		this.codeList.Move(x, y + lblH + eh + S(4), codeW, codeH)
		this.codeList.ModifyCol(2, codeW - S(90) - S(22))
		boxH := eh + S(4) + codeH - btnH - gap   ; ends higher than the list, to fit the button
		put('Codes', boxX, y, w - codeW - gap, boxH)
		this.closeBtn.Move(boxX, y + lblH + boxH + gap, w - codeW - gap, btnH)
	}
}
