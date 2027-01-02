"""Applies the offline demo changes to a clean Telegram-iOS release-13.5 tree. Usage: apply.py <tree>"""
import pathlib
import shutil
import sys

here = pathlib.Path(__file__).resolve().parent
root = pathlib.Path(sys.argv[1]) / "submodules"
core = root / "TelegramCore/Sources"


def edit(path, pairs):
    text = path.read_text(encoding="utf-8")
    for old, new in pairs:
        if text.count(old) != 1:
            raise SystemExit("%s: expected one match, found %d for:\n%s" % (path, text.count(old), old))
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8", newline="\n")


(core / "Demo").mkdir(exist_ok=True)
shutil.copy(here / "DemoScenario.swift", core / "Demo/DemoScenario.swift")

# A new database gets the local account and chat instead of the login screen.
edit(core / "Account/Account.swift", [
    ("                        var state = transaction.getState()\n                        if state == nil, let backupData = backupData {",
     "                        var state = transaction.getState()\n                        if demoOfflineMode, !supplementary, !(state is AuthorizedAccountState) {\n                            state = demoSeed(transaction: transaction)\n                        }\n                        if state == nil, let backupData = backupData {"),
    ("                    if isUpdating {\n                        return .updating(proxy: proxyState)",
     "                    if isUpdating && !demoOfflineMode {\n                        return .updating(proxy: proxyState)"),
])

# The scenario player shows typing through the same manager as the real updates.
edit(core / "Account/Account.swift", [
    ("    private var peerInputActivityManager: PeerInputActivityManager!", "    private(set) var peerInputActivityManager: PeerInputActivityManager!"),
])

# A pressed inline button is answered by the scenario, not by the server.
edit(core / "TelegramEngine/Messages/RequestMessageActionCallback.swift", [
    ("func _internal_requestMessageActionCallback(account: Account, messageId: MessageId, isGame :Bool, password: String?, data: MemoryBuffer?) -> Signal<MessageActionCallbackResult, MessageActionCallbackError> {\n",
     "func _internal_requestMessageActionCallback(account: Account, messageId: MessageId, isGame :Bool, password: String?, data: MemoryBuffer?) -> Signal<MessageActionCallbackResult, MessageActionCallbackError> {\n"
     "    if demoOfflineMode {\n        demoButtonPressed(messageId: messageId, data: data)\n        return .single(.none)\n    }\n"),
])

# No warning badges on the tabs for permissions that were never asked for.
edit(root / "ContactListUI/Sources/ContactsController.swift", [
    (".contains(status) && !suppressed ? \"!\" : nil", ".contains(status) && !suppressed && !demoOfflineMode ? \"!\" : nil"),
])
edit(root / "TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/PeerInfoScreen.swift", [
    ("hasWarning ? \"!\" : otherAccountsBadge", "hasWarning && !demoOfflineMode ? \"!\" : otherAccountsBadge"),
])

# History and the chat list start complete: nothing waits for the server.
edit(core / "SyncCore/SyncCore_StandaloneAccountTransaction.swift", [
    ("    for peerNamespace in peerIdNamespacesWithInitialCloudMessageHoles {\n        messageHoles[",
     "    for peerNamespace in peerIdNamespacesWithInitialCloudMessageHoles where !demoOfflineMode {\n        messageHoles["),
    ("    for peerNamespace in peerIdNamespacesWithInitialCloudMessageHoles {\n        upgradedMessageHoles[",
     "    for peerNamespace in peerIdNamespacesWithInitialCloudMessageHoles where !demoOfflineMode {\n        upgradedMessageHoles["),
    ("            topLevel: ChatListHole(", "            topLevel: demoOfflineMode ? nil : ChatListHole("),
    ("            groups: ChatListHole(", "            groups: demoOfflineMode ? nil : ChatListHole("),
    ("            if threadId == Message.newTopicThreadId {\n                return nil",
     "            if demoOfflineMode || threadId == Message.newTopicThreadId {\n                return nil"),
])

# No connection is ever opened, and the interface shows a normal online state.
edit(core / "Network/Network.swift", [
    ("            let baseTcpConnectionInterfaceFactory = context.makeTcpConnectionInterface\n",
     "            if demoOfflineMode {\n                context.makeTcpConnectionInterface = { _, _ in\n                    return DemoOfflineConnectionInterface()\n                }\n            }\n            let baseTcpConnectionInterfaceFactory = context.makeTcpConnectionInterface\n"),
    ("            #if os(macOS)\n            if rustDisabledReason == nil {\n                rustDisabledReason = networkLivenessDisabledReason()",
     "            if demoOfflineMode {\n                rustDisabledReason = \"offline demo\"\n            }\n            #if os(macOS)\n            if rustDisabledReason == nil {\n                rustDisabledReason = networkLivenessDisabledReason()"),
    ("        return self._connectionStatus.get() |> distinctUntilChanged",
     "        if demoOfflineMode {\n            return .single(.online(proxyAddress: nil))\n        }\n        return self._connectionStatus.get() |> distinctUntilChanged"),
])

# The account record exists from the first launch, and the chat opens by itself.
edit(root / "TelegramUI/Sources/AppDelegate.swift", [
    ("        telegramUIDeclareEncodables()\n        initializeAccountManagement()\n",
     "        telegramUIDeclareEncodables()\n        initializeAccountManagement()\n\n"
     "        if demoOfflineMode {\n"
     "            let _ = accountManager.transaction({ transaction -> Void in\n"
     "                if transaction.getCurrent() == nil {\n"
     "                    let id = transaction.createRecord([.environment(AccountEnvironmentAttribute(environment: .production)), .sortOrder(AccountSortOrderAttribute(order: 0))])\n"
     "                    transaction.setCurrentId(id)\n"
     "                    transaction.removeAuth()\n"
     "                }\n"
     "            }).start()\n"
     "        }\n"),
    ("                    self.mainWindow.viewController = context.rootController\n",
     "                    self.mainWindow.viewController = context.rootController\n"
     "                    if demoOfflineMode && firstTime {\n"
     "                        demoStartPlayer(account: context.context.account)\n"
     "                        context.openChatWithPeerId(peerId: demoChatPeerId, threadId: nil, storyId: nil)\n"
     "                    }\n"),
])

# No permission prompts over the chat.
edit(root / "TelegramUI/Sources/ApplicationContext.swift", [
    ("        if #available(iOS 10.0, *) {\n            let permissionsPosition",
     "        if #available(iOS 10.0, *), !demoOfflineMode {\n            let permissionsPosition"),
])
print("Offline demo changes applied")
