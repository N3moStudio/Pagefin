import Foundation

enum Tool: String, Identifiable, CaseIterable {
    case compress = "Compress PDF"
    case word = "Convert to Word"
    case text = "Extract text"
    case images = "PDF to images"
    case tables = "Tables to Excel"
    case handwriting = "Handwriting"
    case create = "Create PDF"
    case sign = "Sign document"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .create: "doc.badge.plus"
        case .sign: "signature"
        case .compress: "arrow.down.right.and.arrow.up.left"
        case .word: "doc.richtext"
        case .text: "text.alignleft"
        case .images: "photo.on.rectangle"
        case .tables: "tablecells"
        case .handwriting: "pencil.and.scribble"
        }
    }

    var detail: String {
        switch self {
        case .create: "Turn a file or web page into a PDF."
        case .sign: "Add a signature or stamp."
        case .compress: "Shrink a PDF for email or upload."
        case .word: "Make scanned text editable in Word."
        case .text: "Copy printed text from a page."
        case .images: "Save each page as a JPEG or PNG."
        case .tables: "Turn a table into a spreadsheet."
        case .handwriting: "Turn handwritten notes into typed text."
        }
    }

    var heading: String {
        switch self {
        case .create: "Make a PDF"
        case .sign: "Sign a page"
        case .compress: "Fit a file size limit"
        case .word: "Create an editable DOCX"
        case .text: "Copy text without retyping"
        case .images: "One image per page"
        case .tables: "Save rows and columns"
        case .handwriting: "Read a handwritten note"
        }
    }

    var purpose: String {
        switch self {
        case .create:
            "Combine images, convert text or Office files, or save a web page. Office layouts depend on iOS preview support. Check for changed formatting or missing graphics before sharing."
        case .sign:
            "Draw once, reuse a protected signature or add a custom stamp. Drag the mark into place on the page."
        case .compress:
            "Set a size limit for an attachment, then check the finished PDF before sharing. Your original stays unchanged."
        case .word: "Turn the words on a page into paragraphs you can edit in Word. The layout may change."
        case .text: "Select a passage, check a reference number or copy all the text from a scan, PDF or photo."
        case .images: "Pick a page or a range from a PDF or saved scan. Get a separate JPEG or PNG for each page."
        case .tables: "Check the cells in a table, like an invoice or price list, then save an Excel workbook."
        case .handwriting:
            "Pagefin sharpens the ink and tries to turn it into typed text. Check cursive, names and numbers before copying."
        }
    }

    /// Both PDF operations also accept saved library scans, including drafts.
    var pdfOnly: Bool { self == .images || self == .compress }
}
