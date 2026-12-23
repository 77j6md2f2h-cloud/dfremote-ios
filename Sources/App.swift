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

    private var tabBar: some View {
        HStack(spacing: 0) {
            tabItem("开始", 0)
            tabItem("点位", 1)
            tabItem("连接", 2)
        }
        .frame(height: 56)
        .background(Color.white.ignoresSafeArea(edges: .bottom))
        .overlay(Rectangle().frame(height: 0.5).foregroundColor(Theme.stroke), alignment: .top)
    }

    private func tabItem(_ title: String, _ index: Int) -> some View {
        Button {
            tab = index
        } label: {
            Text(title)
                .font(.system(size: 16, weight: tab == index ? .bold : .regular))
                .foregroundColor(tab == index ? Theme.green : Theme.sub)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(.plain)
    }
}
