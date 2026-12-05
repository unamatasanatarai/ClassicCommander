import AppKit

/// The calendar of date fields (`DateField`): its icon opens a calendar in a square popup
/// (`SquarePopup`) right under the field. Picking a day sets the field and sends its action; the
/// calendar stays open until Esc or a click elsewhere, so months can be browsed. One per window
/// serves all its date fields.
final class DateFieldCalendar: NSObject {
    let calendar = NSDatePicker()
    private(set) lazy var popup = SquarePopup(content: calendar)
    /// The field the calendar is open for.
    private(set) weak var target: DateField?

    override init() {
        super.init()
        calendar.datePickerStyle = .clockAndCalendar
        calendar.datePickerElements = .yearMonthDay
        calendar.isBezeled = false
        calendar.drawsBackground = false
        calendar.target = self
        calendar.action = #selector(picked)
    }

    /// Makes `field`'s calendar icon open this calendar under it.
    func attach(_ field: DateField) {
        field.onOpenCalendar = { [weak self] field in
            field.window?.makeFirstResponder(field.textField)   // the keyboard comes back to it when the calendar closes
            self?.show(for: field)
        }
    }

    /// Opens the calendar on `field`'s date under `anchor` (the field itself by default).
    func show(for field: DateField, below anchor: NSView? = nil) {
        guard field.isEnabled else { return }
        target = field
        calendar.dateValue = field.dateValue
        popup.show(below: anchor ?? field)
    }

    /// A day picked: the field takes it and tells its target.
    @objc func picked() {
        guard let field = target else { return }
        field.dateValue = calendar.dateValue
        field.sendAction()
    }

    func close() { popup.close() }
}
