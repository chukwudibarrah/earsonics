// Views/ProblemReportView.swift
import SwiftUI
import EarsonicsCore

/// "Report a Problem". An Apple TV can't send email, so this is a QR code
/// that starts one on a phone, with the report in it.
struct ProblemReportView: View {
    /// Short enough for a phone to read the code from the sofa. The screen
    /// shows the same, so everything that's sent can be seen first.
    let report: ProblemReport
    @Environment(\.dismiss) private var dismiss

    init(report: ProblemReport) {
        self.report = report.shortened(toFit: 1100)
    }

    var body: some View {
        VStack(spacing: 32) {
            Text("Scan with your phone to email a report").font(.headline)
            HStack(alignment: .top, spacing: 60) {
                QRCodeImage(text: report.emailURL.absoluteString)
                    .frame(width: 560, height: 560)
                    .accessibilityLabel("QR code for a problem report by email")
                VStack(alignment: .leading, spacing: 24) {
                    Text("It starts an email with these details, so you can say what went wrong. Nothing is sent until you send it.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text(report.text)
                        .font(.system(size: 19, design: .monospaced))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("problemReport")
                    Text("Your server’s address, your username and password, and what you play aren’t included.")
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .frame(width: 760, alignment: .leading)
            }
            Button("Close") { dismiss() }
        }
        .padding(40)
    }
}
