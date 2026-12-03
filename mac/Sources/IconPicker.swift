import SwiftUI

/// Pick one emoji for a note: suggestions from its title first, then the usual groups.
struct IconPicker: View {
    let current: String?
    let suggestFrom: String
    let pick: (String?) -> Void
    @State private var group = 0

    private var suggested: [String] { Tags.suggestedEmoji(for: suggestFrom, limit: 8) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("note icon")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer()
                if current != nil {
                    Button("use tags instead") { pick(nil) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            if !suggested.isEmpty {
                Text("suggested for “\(suggestFrom.prefix(28))”")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                HStack(spacing: 2) {
                    ForEach(suggested, id: \.self) { cell($0) }
                }
                Divider().padding(.vertical, 1)
            }
            HStack(spacing: 2) {
                ForEach(Array(Tags.emojiGroups.enumerated()), id: \.offset) { index, item in
                    Button { group = index } label: {
                        Text(item.icon).font(.system(size: 13)).frame(width: 26, height: 22)
                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.primary.opacity(group == index ? 0.12 : 0)))
                            .opacity(group == index ? 1 : 0.55)
                    }
                    .buttonStyle(.plain)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 2), count: 8), spacing: 2) {
                ForEach(Tags.emojiGroups[group].emojis, id: \.self) { cell($0) }
            }
        }
        .padding(10)
        .frame(width: 240)
    }

    private func cell(_ emoji: String) -> some View {
        Button { pick(emoji) } label: {
            Text(emoji).font(.system(size: 16)).frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(current == emoji ? 0.16 : 0.0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
