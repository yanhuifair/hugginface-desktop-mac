import SwiftUI

struct InfoBadge: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}

struct ErrorCard: View {
    let message: String
    var retry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("出错了"), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
            if let retry {
                Button(L("重试"), action: retry)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

struct LoginPrompt: View {
    var onGoAccount: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.system(size: 42))
                .foregroundStyle(.secondary)
            Text(L("未登录 Hugging Face"))
                .font(.title3.bold())
            Text(L("该功能需要登录后才能使用。登录后可管理你的仓库、作业等。"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(L("前往账户页登录")) { onGoAccount() }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LogConsole: View {
    let text: String
    var running = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(text)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear
                        .frame(height: 1)
                        .id("log-tail")
                }
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .onChange(of: text.count) {
                if running {
                    proxy.scrollTo("log-tail", anchor: .bottom)
                }
            }
        }
    }
}
