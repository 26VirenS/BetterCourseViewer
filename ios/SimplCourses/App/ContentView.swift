import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// (Build 46) What made the app close unexpectedly last time (CrashCatcher), offered a moment after launch.
    @ObservedObject private var crash = CrashCatcher.shared
    @State private var crashAsk = false
    /// (build 81) The welcome seen: a first launch opens on it; after it (or with a school chosen once), the search itself.
    @AppStorage("welcomeSeen") private var welcomed = false
    /// The search opened from the welcome: its field ready to type in.
    @State private var fromWelcome = false

    var body: some View {
        Group {
            if let host = session.host {
                RootView(host: host)
                    .id(host) // a different school is a different engine
                    .transition(.opacity)
            } else if AppSession.welcomeShot || (!welcomed && AppSession.pickerQuery == nil) {
                WelcomeView {
                    fromWelcome = true
                    welcomed = true
                }
                .transition(.opacity)
            } else {
                SchoolPickerView(focusSearch: fromWelcome)
                    .transition(.opacity)
            }
        }
        // (1.7.5) a school picked or changed crossfades, as the splash does into the app (Engine.setPhase's 0.3s)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.3), value: session.host)
        .animation(reduceMotion ? .easeOut(duration: 0.2) : .easeInOut(duration: 0.3), value: welcomed)
        // (build 82) someone who had a school before this build is not new: no welcome for them, even after signing out
        .onAppear { if session.host != nil, !AppSession.welcomeShot { welcomed = true } }
        .task(id: crash.report) {
            guard crash.report != nil else { return }
            try? await Task.sleep(nanoseconds: 2_500_000_000) // (once the app is up)
            crashAsk = crash.report != nil
        }
        .alert("Simpl Courses closed unexpectedly", isPresented: $crashAsk) {
            Button("Copy Details") {
                UIPasteboard.general.string = crash.report
                crash.clear()
            }
            Button("Not Now", role: .cancel) { crash.clear() }
        } message: {
            Text("The details say what went wrong. Copy them and paste them to whoever is helping you fix it.")
        }
    }
}

/// (build 81) The first thing a new student sees: a welcome, and the way in — searching for their school. Pressed, the
/// search opens with its field ready to type in (SchoolPickerView). Seen once; after that the app opens on the search.
struct WelcomeView: View {
    let search: () -> Void
    @State private var shown = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color.accentColor.opacity(0.22), Color(.systemBackground)], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .background(LinearGradient(colors: [Color.accentColor, Color.indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: Color.accentColor.opacity(0.35), radius: 18, y: 8)
                    .arrive(0, shown)
                VStack(spacing: 10) {
                    Text("Welcome to\nSimpl Courses")
                        .font(.largeTitle.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text("Your classes, grades and due dates from Canvas or Brightspace, simply, on your iPhone.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 28)
                .arrive(1, shown)
                Spacer(minLength: 40)
                VStack(spacing: 14) {
                    Text("To start, find your school.")
                        .font(.headline)
                    Button {
                        Haptics.tap()
                        search()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass")
                                .font(.body.weight(.semibold))
                            Text("Search for your school")
                            Spacer(minLength: 0)
                        }
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .contentShape(Capsule())
                        .modifier(GlassCapsule(interactive: true))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search for your school")
                    .accessibilityHint("Opens the school search")
                }
                .arrive(2, shown)
                Link("Privacy Policy", destination: AppSession.privacyURL)
                    .font(.footnote)
                    .padding(.top, 22)
                    .padding(.bottom, 8)
                    .arrive(3, shown)
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: 520)
        }
        .onAppear { shown = true } // (its pieces arrive one after another)
    }
}
