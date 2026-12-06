import Vapor

/// Emails to rewards members, each with Yoshi at the top: "Happy birthday,
/// brah!" when the birthday bonus punch lands, and "Your free roll is
/// ready, brah!" when a punch card fills up. Only to verified accounts with
/// a linked rewards phone. Sent through EmailSenderFactory, so they're only
/// logged until RESEND_API_KEY is set, and a failure never blocks the punch.
enum LoyaltyEmails {
    struct Message {
        var subject: String
        var text: String
        var html: String
    }

    static func firstName(_ customer: CustomerUserPublic) -> String {
        let name = (customer.nickname?.isEmpty == false ? customer.nickname! : customer.displayName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.split(separator: " ").first.map(String.init) ?? "friend"
    }

    static func birthday(for customer: CustomerUserPublic) -> Message {
        let name = firstName(customer)
        let rewards = PublicBaseURL.get() + "/rewards"
        return message(
            subject: "Happy birthday from Ohana, \(name)! 🎂",
            heading: "Happy birthday, brah!",
            paragraphs: [
                "Aloha \(name)! From all of us at Ohana Belltown, have the best birthday.",
                "We added a bonus punch to your sushi card, on us. Come celebrate with us soon!",
            ],
            button: ("See your punch card", rewards)
        )
    }

    static func rewardReady(for customer: CustomerUserPublic) -> Message {
        let name = firstName(customer)
        let cap = (try? LoyaltyStore.shared.redemptionCap()).map { String(format: "$%.0f", $0) } ?? "$12"
        return message(
            subject: "\(name), your free roll is ready 🍣",
            heading: "Your free roll is ready, brah!",
            paragraphs: [
                "Aloha \(name)! Your sushi punch card is full.",
                "Next time you're in, tell your server and pick any roll \(cap) and under, on us. Mahalo for being part of the ohana!",
            ],
            button: ("See the sushi menu", PublicBaseURL.get() + "/sushi")
        )
    }

    /// The plain-text and HTML versions of one email. The HTML is a single
    /// table-based column with inline styles, which is what email apps
    /// (Gmail, Outlook, Apple Mail) reliably show; Yoshi is a PNG because
    /// most of them don't show SVG.
    static let rewardsFooter = "You're getting this because you have rewards on your Ohana Belltown account. Ohana Belltown, 2207 1st Ave, Seattle, WA 98121."

    static func message(subject: String, heading: String, paragraphs: [String], button: (String, String), footer: String = rewardsFooter) -> Message {
        let base = PublicBaseURL.get()
        let text = ([heading] + paragraphs + ["\(button.0): \(button.1)", "", footer]).joined(separator: "\n\n")
        let body = paragraphs
            .map { "<p style=\"margin:0 0 14px;font-size:16px;line-height:1.5;color:#14101c\">\(SharePages.escape($0))</p>" }
            .joined()
        let html = """
        <!DOCTYPE html>
        <html><body style="margin:0;padding:0;background:#fff4e0">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#fff4e0"><tr><td align="center" style="padding:24px 12px">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border-radius:18px;font-family:Arial,Helvetica,sans-serif">
        <tr><td align="center" style="padding:24px 24px 0;background:#7bdff2;border-radius:18px 18px 0 0">
        <img src="\(base)/images/yoshi.png" width="180" height="198" alt="Yoshi, Ohana's mascot, throwing a shaka" style="display:block;border:0" />
        </td></tr>
        <tr><td style="padding:24px">
        <h1 style="margin:0 0 16px;font-size:24px;line-height:1.25;color:#dc0066">\(SharePages.escape(heading))</h1>
        \(body)
        <p style="margin:22px 0 6px"><a href="\(SharePages.escape(button.1))" style="display:inline-block;padding:12px 22px;border-radius:999px;background:#dc0066;color:#ffffff;font-weight:bold;text-decoration:none">\(SharePages.escape(button.0))</a></p>
        </td></tr>
        <tr><td style="padding:0 24px 22px;font-size:12px;line-height:1.5;color:#4a3f56">\(SharePages.escape(footer))</td></tr>
        </table></td></tr></table>
        </body></html>
        """
        return Message(subject: subject, text: text, html: html)
    }

    static func send(_ message: Message, to customer: CustomerUserPublic, client: Client, logger: Logger) async {
        let sender = EmailSenderFactory.make(client: client, logger: logger)
        do {
            try await sender.send(to: customer.email, subject: message.subject, body: message.text, html: message.html)
        } catch {
            logger.error("Rewards email to customer \(customer.id) failed: \(error)")
        }
    }

    /// After a punch: when it just filled the card (exactly 10 now), email
    /// the member whose account is linked to this phone.
    static func rewardReadyIfJustFilled(_ status: LoyaltyStatus, app: Application) {
        guard status.punches == status.punchesNeeded,
              let customer = CustomerUserStore.shared.findVerified(loyaltyPhone: status.phone) else { return }
        let message = rewardReady(for: customer)
        Task { await send(message, to: customer, client: app.client, logger: app.logger) }
    }
}
