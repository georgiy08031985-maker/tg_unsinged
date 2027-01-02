import Foundation
import Postbox
import SwiftSignalKit
import MtProtoKit

// Offline demo mode: one local account, one local chat, no network.
public let demoOfflineMode: Bool = true

public let demoAccountPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000001))
public let demoChatPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(777000002))

/// A connection that never opens, so nothing leaves the device.
final class DemoOfflineConnectionInterface: NSObject, MTTcpConnectionInterface {
    func setGetLogPrefix(_ getLogPrefix: (() -> String)?) {
    }
    
    func setUsageCalculationInfo(_ usageCalculationInfo: MTNetworkUsageCalculationInfo?) {
    }
    
    func connect(toHost inHost: String, onPort port: UInt16, viaInterface inInterface: String?, withTimeout timeout: TimeInterval, error errPtr: NSErrorPointer) -> Bool {
        return true
    }
    
    func write(_ data: Data) {
    }
    
    func readData(toLength length: UInt, withTimeout timeout: TimeInterval, tag: Int) {
    }
    
    func disconnect() {
    }
    
    func resetDelegate() {
    }
}

private func demoUser(id: PeerId, name: String, username: String?, isBot: Bool) -> TelegramUser {
    return TelegramUser(
        id: id,
        accessHash: .personal(1),
        firstName: name,
        lastName: nil,
        username: username,
        phone: nil,
        photo: [],
        botInfo: isBot ? BotUserInfo(flags: [], inlinePlaceholder: nil) : nil,
        restrictionInfo: nil,
        flags: [],
        emojiStatus: nil,
        usernames: [],
        storiesHidden: nil,
        nameColor: nil,
        backgroundEmojiId: nil,
        profileColor: nil,
        profileBackgroundEmojiId: nil,
        subscriberCount: nil,
        verificationIconFileId: nil
    )
}

// The scenario is read from Documents/demo.json, so that it can change without a new build:
// {"account": "Alex", "bot": {"name": "Shop", "username": "shop_bot"},
//  "history": [{"from": "me", "text": "/start", "ago": 60}, {"from": "bot", "text": "**Hi**", "buttons": [["Buy", "Help"]]}],
//  "replies": {"Buy": [{"after": 0.2, "typing": true}, {"after": 1.5, "text": "Done", "buttons": [["OK"]], "edit": true}], "*": []}}
// "replies" are keyed by the text of a sent message or of a pressed button. "*" answers everything else.
// Documents/demo-play.json, a list of the same events, is played once as soon as it appears.
private func demoDocumentPath(_ name: String) -> String {
    return NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0] + "/" + name
}

private func demoReadJson(_ name: String) -> Any? {
    guard let data = FileManager.default.contents(atPath: demoDocumentPath(name)) else {
        return nil
    }
    return try? JSONSerialization.jsonObject(with: data, options: [])
}

private func demoScenario() -> [String: Any] {
    if let scenario = demoReadJson("demo.json") as? [String: Any] {
        return scenario
    }
    return [
        "history": [
            ["from": "me", "text": "/start", "ago": 80.0],
            ["from": "bot", "text": "Привет! Это проверка чата без сети 👋", "ago": 60.0],
            ["from": "me", "text": "Вижу тебя", "ago": 40.0],
            ["from": "bot", "text": "**Отлично.** Ниже должна быть кнопка.", "ago": 20.0, "buttons": [["Открыть"]]]
        ] as [[String: Any]],
        "replies": [
            "*": [
                ["after": 0.5, "typing": true],
                ["after": 1.8, "text": "Ответ по сценарию"]
            ] as [[String: Any]]
        ]
    ]
}

private func demoContent(_ event: [String: Any]) -> (text: String, attributes: [MessageAttribute]) {
    var text = ""
    var entities: [MessageTextEntity] = []
    for (index, part) in ((event["text"] as? String) ?? "").components(separatedBy: "**").enumerated() {
        let start = text.utf16.count
        text += part
        if index % 2 == 1 && !part.isEmpty {
            entities.append(MessageTextEntity(range: start ..< text.utf16.count, type: .Bold))
        }
    }
    var attributes: [MessageAttribute] = []
    if !entities.isEmpty {
        attributes.append(TextEntitiesMessageAttribute(entities: entities))
    }
    if let titles = event["buttons"] as? [[String]], !titles.isEmpty {
        var rows: [ReplyMarkupRow] = []
        for row in titles {
            rows.append(ReplyMarkupRow(buttons: row.map { title -> ReplyMarkupButton in
                return ReplyMarkupButton(title: title, titleWhenForwarded: nil, action: .callback(requiresPassword: false, data: MemoryBuffer(data: title.data(using: .utf8) ?? Data())), style: nil)
            }))
        }
        attributes.append(ReplyMarkupMessageAttribute(rows: rows, flags: [.inline], placeholder: nil))
    }
    return (text, attributes)
}

private func demoMessage(id: MessageId, timestamp: Int32, incoming: Bool, event: [String: Any]) -> StoreMessage {
    let content = demoContent(event)
    return StoreMessage(
        id: id,
        customStableId: nil,
        globallyUniqueId: nil,
        groupingKey: nil,
        threadId: nil,
        timestamp: timestamp,
        flags: incoming ? [.Incoming] : [],
        tags: [],
        globalTags: [],
        localTags: [],
        forwardInfo: nil,
        authorId: incoming ? demoChatPeerId : demoAccountPeerId,
        text: content.text,
        attributes: content.attributes,
        media: []
    )
}

private func demoNextMessageId(_ transaction: Transaction) -> MessageId {
    let top = transaction.getTopPeerMessageId(peerId: demoChatPeerId, namespace: Namespaces.Message.Cloud)?.id ?? 0
    return MessageId(peerId: demoChatPeerId, namespace: Namespaces.Message.Cloud, id: top + 1)
}

func demoSeed(transaction: Transaction) -> AuthorizedAccountState {
    let now = Int32(Date().timeIntervalSince1970)
    let scenario = demoScenario()
    let bot = scenario["bot"] as? [String: Any]
    let users: [Peer] = [
        demoUser(id: demoAccountPeerId, name: (scenario["account"] as? String) ?? "Demo", username: nil, isBot: false),
        demoUser(id: demoChatPeerId, name: (bot?["name"] as? String) ?? "Demo Bot", username: (bot?["username"] as? String) ?? "demo_bot", isBot: true)
    ]
    transaction.updatePeersInternal(users, update: { _, updated in
        return updated
    })
    // An open chat shows nothing until the full profile is known, and there is no server to ask.
    transaction.updatePeerCachedData(peerIds: Set([demoAccountPeerId, demoChatPeerId]), update: { _, _ in
        return CachedUserData().withUpdatedBusinessIntro(nil)
    })
    
    let history = (scenario["history"] as? [[String: Any]]) ?? []
    var messages: [StoreMessage] = []
    for (index, event) in history.enumerated() {
        let ago = (event["ago"] as? NSNumber)?.int32Value ?? Int32(history.count - index) * 20
        messages.append(demoMessage(
            id: MessageId(peerId: demoChatPeerId, namespace: Namespaces.Message.Cloud, id: Int32(index + 1)),
            timestamp: now - ago,
            incoming: (event["from"] as? String) != "me",
            event: event
        ))
    }
    let _ = transaction.addMessages(messages, location: .UpperHistoryBlock)
    
    let lastId = Int32(history.count)
    transaction.resetIncomingReadStates([demoChatPeerId: [Namespaces.Message.Cloud: .idBased(maxIncomingReadId: lastId, maxOutgoingReadId: lastId, maxKnownId: lastId, count: 0, markedUnread: false)]])
    transaction.updatePeerChatListInclusion(demoChatPeerId, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
    
    let state = AuthorizedAccountState(isTestingEnvironment: false, masterDatacenterId: 2, peerId: demoAccountPeerId, state: AuthorizedAccountState.State(pts: 1, qts: 0, date: now, seq: 1), invalidatedChannels: [])
    transaction.setState(state)
    return state
}

/// Plays the bot's side of the chat. Lives on the main queue.
private final class DemoPlayer {
    private let account: Account
    private let unsentDisposable = MetaDisposable()
    private var delivering = Set<MessageId>()
    private var timer: Foundation.Timer?
    
    init(account: Account) {
        self.account = account
        self.unsentDisposable.set((account.postbox.unsentMessageIdsView()
        |> deliverOnMainQueue).start(next: { [weak self] view in
            self?.deliver(ids: view.ids.filter { $0.peerId == demoChatPeerId })
        }))
        let timer = Foundation.Timer(timeInterval: 0.2, repeats: true, block: { [weak self] _ in
            guard let events = demoReadJson("demo-play.json") as? [[String: Any]] else {
                return
            }
            try? FileManager.default.removeItem(atPath: demoDocumentPath("demo-play.json"))
            self?.play(events, messageId: nil)
        })
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
    
    /// Messages sent from the input field: marks each as sent, then answers it.
    private func deliver(ids: Set<MessageId>) {
        for id in ids.subtracting(self.delivering) {
            self.delivering.insert(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: { [weak self] in
                guard let self = self else {
                    return
                }
                let _ = (self.account.postbox.transaction { transaction -> String in
                    var text = ""
                    let sentId = demoNextMessageId(transaction)
                    transaction.updateMessage(id, update: { message in
                        text = message.text
                        return .update(StoreMessage(id: sentId, customStableId: nil, globallyUniqueId: nil, groupingKey: message.groupingKey, threadId: message.threadId, timestamp: message.timestamp, flags: [], tags: message.tags, globalTags: message.globalTags, localTags: message.localTags, forwardInfo: nil, authorId: demoAccountPeerId, text: message.text, attributes: message.attributes, media: message.media))
                    })
                    return text
                }
                |> deliverOnMainQueue).start(next: { [weak self] text in
                    self?.answer(text, messageId: nil)
                })
            })
        }
    }
    
    func answer(_ key: String, messageId: MessageId?) {
        guard let replies = demoScenario()["replies"] as? [String: Any] else {
            return
        }
        if let events = (replies[key] ?? replies["*"]) as? [[String: Any]] {
            self.play(events, messageId: messageId)
        }
    }
    
    private func play(_ events: [[String: Any]], messageId: MessageId?) {
        for event in events {
            let after = (event["after"] as? NSNumber)?.doubleValue ?? 0.0
            DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: { [weak self] in
                self?.perform(event, messageId: messageId)
            })
        }
    }
    
    private func perform(_ event: [String: Any], messageId: MessageId?) {
        let space = PeerActivitySpace(peerId: demoChatPeerId, category: .global)
        if let typing = event["typing"] as? Bool, typing {
            self.account.peerInputActivityManager.addActivity(chatPeerId: space, peerId: demoChatPeerId, activity: .typingText)
            let _ = (self.account.postbox.transaction { transaction -> Void in
                if let top = transaction.getTopPeerMessageId(peerId: demoChatPeerId, namespace: Namespaces.Message.Cloud) {
                    transaction.applyOutgoingReadMaxId(top)
                }
            }).start()
        }
        guard event["text"] is String else {
            return
        }
        self.account.peerInputActivityManager.removeActivity(chatPeerId: space, peerId: demoChatPeerId, activity: .typingText)
        let incoming = (event["from"] as? String) != "me"
        let edit = (event["edit"] as? Bool) ?? false
        let _ = (self.account.postbox.transaction { transaction -> Void in
            let top = transaction.getTopPeerMessageId(peerId: demoChatPeerId, namespace: Namespaces.Message.Cloud)
            if edit, let id = messageId ?? top {
                transaction.updateMessage(id, update: { message in
                    return .update(demoMessage(id: id, timestamp: message.timestamp, incoming: message.flags.contains(.Incoming), event: event))
                })
                return
            }
            if incoming, let top = top {
                transaction.applyOutgoingReadMaxId(top)
            }
            let message = demoMessage(id: demoNextMessageId(transaction), timestamp: Int32(Date().timeIntervalSince1970), incoming: incoming, event: event)
            let _ = transaction.addMessages([message], location: .UpperHistoryBlock)
        }).start()
    }
}

private var demoPlayer: DemoPlayer?

public func demoStartPlayer(account: Account) {
    demoPlayer = DemoPlayer(account: account)
}

func demoButtonPressed(messageId: MessageId, data: MemoryBuffer?) {
    guard let data = data, let title = String(data: data.makeData(), encoding: .utf8) else {
        return
    }
    DispatchQueue.main.async {
        demoPlayer?.answer(title, messageId: messageId)
    }
}
