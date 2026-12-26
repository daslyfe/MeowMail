import SwiftUI

/// The HELP tab: the one place that explains the app. One section per area,
/// in the order they appear on screen. When a control changes, change its help here too.
struct HelpView: View {
    var body: some View {
        VStack(spacing: 0) {
            PaneHeader { Text("HELP") }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HelpSection(title: "ACCOUNTS", notes: [
                        "THE LEFT RAIL HAS ONE LETTER PER GMAIL ACCOUNT. CLICK ONE TO SWITCH.",
                        "*: NEW THREADS IN THAT ACCOUNT SINCE YOU LAST OPENED IT.",
                        "!: ITS SIGN-IN EXPIRED. USE >>RECONNECT AT THE TOP OF ITS CHANNELS.",
                        "[+]: CONNECT ANOTHER GMAIL ACCOUNT.",
                        "REMOVE ACCOUNT (RIGHT-CLICK OR LONG-PRESS THE LETTER): FORGETS THE ACCOUNT ON THIS DEVICE, WITH ITS CHANNELS, PROJECTS AND PINS. YOUR GMAIL IS NOT CHANGED.",
                    ])
                    HelpSection(title: "CHANNELS", notes: [
                        ">>NEW: WRITE A NEW EMAIL.",
                        "TO / CC: TYPE PART OF A NAME OR ADDRESS, THEN CLICK A SUGGESTION OR PRESS RETURN FOR THE TOP ONE.",
                        "# THREADS: YOUR INBOX WITHOUT THE PROMOTIONS AND SOCIAL TABS, PLUS THREADS YOU STARTED THAT NOBODY HAS ANSWERED YET.",
                        "NEW:N: THREADS WITH UNREAD MAIL THAT ARRIVED SINCE YOU LAST OPENED THE CHANNEL.",
                    ])
                    HelpSection(title: "PEOPLE", notes: [
                        "[+]: MAKE A CHANNEL FOR ONE OR MORE EMAIL ADDRESSES. IT SHOWS EVERY THREAD THEY ARE ON AS SENDER, TO OR CC, ARCHIVED ONES INCLUDED.",
                        "PEOPLE YOU'VE EMAILED: CLICK A NAME TO ADD THEIR ADDRESS. THE FIRST ONE ALSO NAMES THE CHANNEL.",
                        "EDIT CHANNEL / DELETE CHANNEL: RIGHT-CLICK OR LONG-PRESS A CHANNEL.",
                        "HIDDEN LINES (IN EDIT CHANNEL): PASTE A SIGNATURE TO HIDE THOSE LINES IN THAT CHANNEL.",
                    ])
                    HelpSection(title: "PROJECTS", notes: [
                        "[+]: MAKE A PROJECT, SUCH AS ONE FOR A SHOW OR A TRIP. IT HOLDS ONLY THE THREADS YOU PUT IN IT.",
                        "DRAG A THREAD FROM THE THREAD LIST ONTO A PROJECT TO ADD IT. THE PROJECT IS OUTLINED WHILE YOU HOVER OVER IT.",
                        "ADD TO PROJECT: RIGHT-CLICK OR LONG-PRESS A THREAD. USE THIS ON IPHONE, WHERE THE LIST AND THE PROJECTS ARE ON DIFFERENT SCREENS.",
                        "REMOVE FROM PROJECT: RIGHT-CLICK OR LONG-PRESS A THREAD INSIDE THE PROJECT.",
                        "RENAME PROJECT / DELETE PROJECT: RIGHT-CLICK OR LONG-PRESS THE PROJECT.",
                        "PROJECTS ARE KEPT ON THIS DEVICE ONLY. THEY DON'T CHANGE GMAIL AND DON'T APPEAR ON YOUR OTHER DEVICES.",
                    ])
                    HelpSection(title: "THREAD LIST", notes: [
                        "[R]: CHECK FOR NEW MAIL NOW. IT SHOWS [..] WHILE CHECKING.",
                        "*: THE THREAD HAS UNREAD MAIL. OPENING IT MARKS IT READ IN GMAIL.",
                        "[P]: PINNED TO THE TOP OF THIS CHANNEL. PIN TO TOP OF CHANNEL / UNPIN: RIGHT-CLICK OR LONG-PRESS.",
                        "FILES:N: HOW MANY ATTACHMENTS THE THREAD HAS. THREADS THAT ARRIVED AS A PREVIEW SHOW IT AFTER YOU OPEN THEM.",
                    ])
                    HelpSection(title: "SEARCH", notes: [
                        "SEARCH GMAIL: TYPE AND PRESS RETURN. IT SEARCHES ALL OF THE ACCOUNT, NOT JUST THIS CHANNEL, AND TAKES GMAIL'S SEARCH WORDS SUCH AS FROM:, SUBJECT: AND HAS:ATTACHMENT.",
                        "> SEARCHING...: THE SEARCH IS RUNNING. RESULTS APPEAR AS THEY ARRIVE.",
                        "HITS:N: HOW MANY THREADS MATCHED. AT MOST 50 ARE SHOWN.",
                        "CLEAR THE BOX TO GO BACK TO THE CHANNEL. A NEW SEARCH STOPS THE ONE BEFORE IT.",
                    ])
                    HelpSection(title: "THREAD", notes: [
                        "MESSAGES READ LIKE A CHAT. QUOTED HISTORY AND SIGNATURES ARE HIDDEN.",
                        "[+] SHOW QUOTED / [-] HIDE QUOTED: SHOW THE WHOLE MESSAGE.",
                        "SENTENCES ENDING IN ? ARE SHOWN IN THE QUESTIONS COLOUR. A QUESTION SPLIT ACROSS LINES IS ONLY COLOURED FROM ITS LAST LINE. EMAILS WITH A DESIGNED LAYOUT, SUCH AS NEWSLETTERS, SHOW AS A PAGE AND AREN'T COLOURED.",
                        ">>OPEN: DOWNLOAD AND PREVIEW AN ATTACHMENT.",
                        "> LOADING MESSAGES: THE THREAD'S TEXT IS DOWNLOADING. NEW THREADS ARRIVE AS SENDER, SUBJECT AND PREVIEW FIRST, AND THEIR MESSAGES LOAD WHEN YOU OPEN THEM.",
                    ])
                    HelpSection(title: "REPLY AND NEW EMAIL", notes: [
                        "[+] REPLY TO ...: SHOW AND EDIT WHO THE REPLY GOES TO. IT STARTS WITH EVERYONE ON THE LAST MESSAGE.",
                        ">>FILE / >>PHOTO: ATTACH A FILE OR PHOTO. [X] REMOVES IT.",
                        "[+] SHOW ATTACHMENTS (N): LIST EVERY FILE IN THE THREAD ABOVE THE REPLY BOX. FILTER BY TYPE (IMG, DOC, OTHER) OR SENDER, FIND BY NAME, AND SORT BY DATE, NAME, SIZE OR SENDER. PICK THE SAME SORT AGAIN TO FLIP ITS ORDER.",
                        "! ATTACHMENTS ARE OVER GMAIL'S 25 MB LIMIT: REMOVE SOME TO SEND.",
                        ">>SEND: SEND IT. IF YOU ADDED SOMEONE NEW TO A THREAD, YOU'RE ASKED FIRST, BECAUSE THEY CAN READ THE QUOTED HISTORY.",
                        ">>SEND IS OFF UNTIL THE THREAD'S MESSAGES HAVE LOADED, SO THE REPLY QUOTES THEM.",
                        "A NEW EMAIL SHOWS IN # THREADS AS SOON AS IT'S SENT.",
                    ])
                    HelpSection(title: "SETTINGS", notes: [
                        "COLOURS: RECOLOUR THE APP AS YOU PICK. QUESTIONS IS THE COLOUR OF QUESTIONS IN MESSAGES. >>RESET COLOURS RESTORES ALL SIX.",
                        "FONT: [<] AND [>] STEP THROUGH THE FONTS, OR PICK ONE FROM THE LIST. SOME FONTS AREN'T MONOSPACED, SO TEXT WON'T LINE UP IN COLUMNS.",
                        "FONT SIZE: THE MESSAGE TEXT SIZE, 9 TO 32. EVERYTHING ELSE SCALES WITH IT. DEFAULT 16.",
                    ])
                    HelpSection(title: "SYNC", notes: [
                        "WHILE THE APP IS OPEN IT CHECKS GMAIL EVERY MINUTE, AND ASKS ONLY FOR WHAT CHANGED.",
                        "THE FIRST CHECK FOR A NEW ACCOUNT TAKES ABOUT A MINUTE.",
                        "GMAIL LIMITS HOW MUCH EACH ACCOUNT CAN ASK FOR PER MINUTE. THE APP PACES ITSELF TO STAY UNDER IT. IF GMAIL STILL REFUSES, CHECKS PAUSE FOR A MINUTE.",
                    ])
                    HelpSection(title: "GESTURES", rows: [
                        ("DRAG A THREAD ONTO A PROJECT", "ADD IT TO THE PROJECT"),
                        ("RIGHT-CLICK / LONG-PRESS", "MENU FOR A THREAD, CHANNEL OR ACCOUNT"),
                        ("SWIPE A THREAD LEFT (IPHONE)", "PIN / UNPIN"),
                        ("PULL DOWN THE THREAD LIST", "CHECK FOR NEW MAIL"),
                        ("DOUBLE-CLICK THE FONT SIZE SLIDER", "RESET TO 16"),
                    ])
                    HelpSection(title: "SHORTCUTS", rows: [
                        ("CMD+R", "CHECK FOR NEW MAIL"),
                        ("CMD+RETURN", "SEND"),
                        ("RETURN IN SEARCH", "SEARCH GMAIL"),
                    ], last: true)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
    }
}

/// `// TITLE`, then notes or key/value rows, ruled off from the next section.
private struct HelpSection: View {
    var title: String
    var notes: [String] = []
    var rows: [(String, String)] = []
    var last = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(title: title)
            ForEach(notes, id: \.self) { note in
                Text(note)
                    .font(.mono(Theme.small))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(rows, id: \.0) { key, value in
                HStack(alignment: .top, spacing: 12) {
                    Text(key)
                    Spacer(minLength: 12)
                    Text(value).multilineTextAlignment(.trailing)
                }
                .font(.mono())
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(Theme.border).frame(height: 1) }
        }
    }
}
