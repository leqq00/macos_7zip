import AppKit

/// 统一的 NSTableView 文本单元格工厂：主应用与快速查看扩展共用，避免 4 处重复搭建约束。
@MainActor
enum LabelCellFactory {
    static func makeCell(in tableView: NSTableView, identifier: String,
                         lineBreakMode: NSLineBreakMode = .byTruncatingMiddle) -> NSTableCellView {
        let id = NSUserInterfaceItemIdentifier(identifier)
        if let reused = tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView {
            return reused
        }
        let cell = NSTableCellView(frame: .zero)
        cell.identifier = id
        let tf = NSTextField(labelWithString: "")
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.lineBreakMode = lineBreakMode
        tf.font = NSFont.systemFont(ofSize: 12)
        cell.addSubview(tf)
        cell.textField = tf
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
