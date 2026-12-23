import SwiftUI

@main
struct DFRemoteApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    @ObservedObject private var client = RemoteClient.shared
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                Theme.bg
                switch tab {
                case 0:
                    StartView(client: client)
                case 1:
                    PointsView(client: client)
                default:
                    ConnView(client: client)
                }
            }
            tabBar
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text("DF远程")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                Text("· 遥控端")
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Circle()
                    .fill(client.connected ? Color.green : Color.white.opacity(0.45))
                    .frame(width: 9, height: 9)
                Text(client.statusText)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(1)
            }
            Text("手机控手机 · IPv6 网络通道")
                .font(.system(size: 12.5))
                .foregroundColor(.white.opacity(0.8))
            Text("iOS 版 v1.1")
                .font(.system(size: 12.5))
                .foregroundColor(.white.opacity(0.8))
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.green.ignoresSafeArea(edges: .top))
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabItem("开始", 0)
            tabItem("点位", 1)
            tabItem("连接", 2)
        }
        .frame(height: 52)
        .background(Theme.green.ignoresSafeArea(edges: .bottom))
    }

    private func tabItem(_ title: String, _ index: Int) -> some View {
        Button {
            tab = index
        } label: {
            Text(title)
                .font(.system(size: 16, weight: tab == index ? .bold : .regular))
                .foregroundColor(tab == index ? .white : .white.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
    }
}
