//
//  ContentView.swift
//  markdown-notes-ios
//
//  Created by Vidwa De Seram on 2026-01-07.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = GitHubAuthViewModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    statusView
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("GitHub Sign-In")
            .task {
                await viewModel.bootstrap()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect GitHub")
                .font(.largeTitle.bold())
            Text("Authenticate with GitHub to sync markdown notes and load your repositories.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch viewModel.phase {
        case .loading:
            ProgressView("Preparing OAuth session…")
                .frame(maxWidth: .infinity, alignment: .leading)
        case .missingConfiguration(let message):
            configurationWarning(message: message)
        case .connected:
            if let profile = viewModel.profile {
                connectedView(profile: profile)
            }
        case .signingIn, .ready, .error:
            VStack(alignment: .leading, spacing: 16) {
                Text("Use the secure GitHub OAuth flow to continue. Ensure the `.env` values match the OAuth app that lives in your GitHub Developer Settings.")
                    .font(.subheadline)
                actionButtons
            }
        }

        if let details = viewModel.detailMessage {
            Text(details)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func configurationWarning(message: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("GitHub secrets missing", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(message)
                .font(.subheadline)
            Text("Copy `.env.example` to `.env`, add your GitHub OAuth credentials, and rebuild the app. The values are copied into the app bundle at build time.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Reload configuration") {
                Task {
                    await viewModel.refreshConfiguration()
                }
            }
            .buttonStyle(.bordered)
        }
    }

    private func connectedView(profile: GitHubProfile) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                AsyncImage(url: profile.avatarURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        Image(systemName: "person.crop.circle.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(.secondary)
                    case .empty:
                        ProgressView()
                    @unknown default:
                        EmptyView()
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(.circle)

                VStack(alignment: .leading, spacing: 4) {
                    Text(profile.name ?? profile.login)
                        .font(.headline)
                    Text("@\(profile.login)")
                        .foregroundStyle(.secondary)
                }
            }

            Text("You're connected to GitHub. You can now sync notes, browse repositories, and perform authenticated operations.")
                .font(.subheadline)

            Button(role: .destructive) {
                viewModel.signOut()
            } label: {
                Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Button {
                viewModel.signIn()
            } label: {
                Label(viewModel.actionTitle, systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canStartSignIn)
        }
    }

    private var actionButtons: some View {
        VStack(alignment: .leading, spacing: 12) {
            if viewModel.phase == .signingIn {
                ProgressView("Contacting GitHub…")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                viewModel.signIn()
            } label: {
                Label(viewModel.actionTitle, systemImage: "lock.open.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!viewModel.canStartSignIn)

            if case .error(let message) = viewModel.phase {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

#Preview {
    ContentView()
}
