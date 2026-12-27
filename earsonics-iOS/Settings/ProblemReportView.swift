// earsonics-iOS/Settings/ProblemReportView.swift
import SwiftUI
import EarsonicsCore
#if os(iOS)
import UIKit
#endif

/// "Report a Problem": shows exactly what's in the report, then opens an
/// email with it. Nothing is sent from here.
struct ProblemReportView: View {
    let report: ProblemReport
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var cannotEmail = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("This opens an email with the details below, so you can say what went wrong. Nothing is sent until you send the email.")
                Text("Your server’s address, your username and password, and what you play aren’t included.")
                    .foregroundStyle(Palette.secondaryText)
                Text(report.text)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(cornerRadius: 16, padding: 14)
                    .accessibilityIdentifier("problemReport")
            }
            .padding()
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc", action: copy)
                    .buttonStyle(.bordered)
                Button("Email Report", systemImage: "envelope", action: email)
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .padding()
            .background(.bar)
        }
        .appBackground()
        .navigationTitle("Report a Problem")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        }
        #endif
        .alert("No email app is set up", isPresented: $cannotEmail) {
            Button("Copy Report", action: copy)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Copy the report and send it to \(ProblemReport.address).")
        }
    }

    private func email() {
        openURL(report.emailURL) { opened in cannotEmail = !opened }
    }

    private func copy() {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report.text, forType: .string)
        #else
        UIPasteboard.general.string = report.text
        #endif
        copied = true
    }
}
