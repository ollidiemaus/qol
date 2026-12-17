# Combat log, tooltips, chat, loot, auction sales, bags and mail

Part of the [developer notes](../DEVELOPMENT.md); their rules for touching Blizzard frames apply here.

The combat log can't be closed in the default UI, and the dock's own functions (`FCF_Close`,
`FCF_UnDockFrame`) write to the chat frames and the dock. So `ChatFrame2` goes to the hidden holder
and its tab is scaled down to 0.001: the dock gives every tab its parent, width and anchor again on
each update (each tab hangs on the right edge of the one before), but never its scale, so the tab
takes no room and the next tab closes the gap.

The vendor price line reads Shift (`IsShiftKeyDown`) once, while the tooltip data processor builds
the item tooltip, and QoL never listens for modifier changes or refreshes a tooltip itself: that
would call the game's tooltip rebuild (`RefreshData`, `SetBagItem`, ...) from insecure code, which
can blank tooltips holding secret lines. Bag, bank and merchant buttons rebuild their own tooltip
about every 0.2 s while hovered, so the line flips there anyway; a chat link or quest reward keeps
what it showed when it opened.

Classic Era (1.15) has no tooltip data processor: `Blizzard_SharedXMLGame.toc` loads
`TooltipDataHandler.lua` for every game type but vanilla. Its tooltips still run the scripts older
clients had, so there `Tooltips.InitScripts` hooks them (`HookScript`, which runs after the game's
own handler and leaves it in place) on `GameTooltip`, `ItemRefTooltip` and the two comparison
tooltips: `OnTooltipSetItem`, `OnTooltipSetSpell` and `OnTooltipSetUnit` add the ID lines (the item
from `GetItem`'s link, the spell from `GetSpell`, the NPC from `UnitGUID` of `GetUnit`'s unit), and
the item one the vendor price on `GameTooltip` and `ItemRefTooltip`. Quests, currencies and
achievements have no such script, so those IDs don't show there (Classic Era has neither of the
last two anyway). The game's own sell price comes from `OnTooltipAddMoney`, which the client runs
while it builds an item tooltip, before `OnTooltipSetItem`; the frame's handler
(`GameTooltip_OnTooltipAddMoney`) adds a `Sell Price: <money>` line, or a heading and two lines for
a price range. Lines can't be taken out of a tooltip, so the `OnTooltipAddMoney` hook notes which
line the game's is (`NumLines`; a range is kept, as on retail), and where QoL can price the item the
`OnTooltipSetItem` hook turns that line into the vendor line in place, after checking it still
starts with `SELL_PRICE` (another addon's money hook may have run first and added a line; then the
game's line stays and QoL adds none): the label in the line's left
font string (`<tooltip>TextLeft<n>`), the money in its right one, shown, then `Show()` to fit the
tooltip to the new text. Without a game line it adds its own line, as on retail. `OnTooltipCleared`
forgets the noted line, so one left over from an item tooltip the client gave up on can't be
rewritten in the next one. Classic Era hands out no secret values and these tooltips aren't
protected, so the hooks and the font string writes can't taint anything that matters there; on
Forever and retail, which have the data processor, none of this runs.
Classic Era has no `GetProcessingTooltipInfo`, so a stack's size comes only from the hovered
button's `count`, which Blizzard's item buttons carry (`SetItemButtonCount`); a bag addon's
button without it gets the price of one with Shift held too.

The tooltips Forever's controller interface shows for new buffs come from the buff frame
(`BuffFrameMixin:Update` queues each aura gained or refreshed, `ShowNextAuraForTooltip` shows it
for 4 seconds) in `BuffFrameTooltip`, which nothing else uses: pointing at a buff or selecting it
with the controller shows `GameTooltip`. So the option adds a pre-call for the `UnitAura` type to the
game's tooltip data processor, which returns true for `BuffFrameTooltip`: `ProcessInfo` then stops
before it adds lines and shows the tooltip, on the first show and on each rebuild. Only aura
tooltips, as the game fills this one only through `SetUnitAuraByAuraInstanceID`; go to all types only
if a pop-up still gets through in the game. The processor can't remove a call, so it's added once, the
first time the option is on, and looks at the option and `ns.IsControllerUI()` each time: no interface
switch event to miss. It reads nothing from the tooltip's data, which can hold secret values. A pop-up
already up when the option is turned on runs out (4 seconds); if the game builds that one again
meanwhile, it's empty until then, as `ProcessInfo` clears the lines before the pre-calls and doesn't
hide it.

Two other ways were tried first:

- The hidden holder, like the frames above: the tooltip never showed, but on the Steam Deck pointing
  at a buff then showed no tooltip either, and after the game menu closed the cursor jumped to the
  middle as usual but stayed in sight (2026-10, cause not found in the UI code). The tooltip doesn't
  show now either, but the pre-call doesn't move or write to the frame. If this comes back, return to
  the fade and apply it again after each rebuild.
- The fade: `SetAlpha(0)`, again from an `OnShow` hook, as the game's controller action bar editor
  hides its own tooltip (`GamepadActionBarEditFrameMixin`). That cured both (confirmed 2026-10-11), but
  a pop-up still showed now and then. The likely cause, read from the UI source and not reproduced:
  `OnShow` runs only when the tooltip goes from hidden to shown, and while it's shown,
  `TOOLTIP_DATA_UPDATE` makes the game rebuild it and call `Show()` without `OnShow`; if the client
  gives it its alpha back then, it appears. Also, the hook was only added if the controller interface
  was on at login or when the switch event came.

The game has a setting for it too, `GamepadShowAutoAuraTooltip`, which isn't in its options. It's left alone:
`CVarCallbackRegistry` caches it and the buff frame reads it on every aura change, and a
`SetCVar` from our code would fire `CVAR_UPDATE`, whose handler writes that cache without the
`issecure()` check its reads have. If that handler runs with our taint, every later read would taint
the buff frame's update, where right-clicking a buff calls `CancelUnitBuff`.

Names in chat in class color are the game's own setting: `chatClassColorOverride` "0" means always
(see `ChatFrameUtil.ShouldColorChatByClass`). Turning the option off gives the setting its default.

Faster auto loot touches no Blizzard frame: the loot window isn't hidden, moved or hooked. On
`LOOT_READY` it calls `LootSlot` for every slot, the last first, as Leatrix Plus does, and the game
leaves what it can't take in the window (full bags, a bind confirmation, a roll). It acts only when
the event's `autoloot` argument says the game auto loots. Leatrix compares the Auto Loot setting with
the auto loot key instead, which misses Forever's controller: tapping or holding the interact button
switches auto loot through `C_AutoLoot.SetUseAutoLootToggle`, and the event's flag has that too. The
event can come more than once for the same loot, so loot is taken at most once in 0.3 s (Leatrix's
throttle). While the option is off, nothing listens to `LOOT_READY` (`ns.Events:Off`).

The auction sale sound only hears events: no Blizzard frame is touched or hooked and no chat filter
installed (a filter would run our code in the chat frame's message handling), so nothing can taint.
It listens for both ways the client can announce an auction sale:

- `AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION` and `AUCTION_HOUSE_SHOW_NOTIFICATION` with
  `Enum.AuctionHouseNotification.AuctionSold`. Forever's, retail's and Classic Era's event routing
  has both; its handler writes the chat line with `ChatFrameUtil.AddSystemMessage`, which sends no
  `CHAT_MSG_SYSTEM`.
- `CHAT_MSG_SYSTEM` matching `ERR_AUCTION_SOLD_S`, the string that handler uses, as a pattern for
  the whole line. The string differs per client and language: `%s` or `%1$s` (German), and grammar
  escapes the client may or may not have replaced by then (`|2 ` in French, `|1...;...;` in Classic
  Era's Korean), so those match anything.

The UI code doesn't say which a sale sends, so both stay, and the 1 s throttle makes a sale announced
both ways ring once. Silent sales don't extend it. Both payloads go through `ns.IsUsable` first, as
they could be secret on retail. A WoW Token sale has its own event, which nothing listens to. While
the option is off, nothing listens at all. The preview calls `AuctionSaleSound.Play` directly, past
the throttle. `docs/dev/auction-sale-sound.py` synthesizes `Media/AuctionSale.ogg` (numpy and
soundfile, whose wheel brings the Vorbis encoder). The client finds a new file only when it starts.

Sort on open runs `C_Container.SortBags()`, the call behind Blizzard's sort button, when the player
opens their bags themselves. Nothing of Blizzard's is written or moved, and it stays taint-safe this way:

- It hears of an open from Blizzard's `ContainerFrame.OpenBag` EventRegistry callback, which
  `ContainerFrame_OnShow` triggers for every bag frame. The combined bag gets there too
  (`ContainerFrameCombinedBagsMixin:OnShow` calls `ContainerFrameTokenWatcherMixin.OnShow`, which calls it),
  so one callback covers the combined bag in both interfaces and separate bags, and no script of a
  frame is hooked. The frame's `GetID()` (a widget method) says which bag: from the backpack to
  `NUM_TOTAL_BAG_FRAMES` count, so the keyring (-1) and the bank bags don't. The combined bag has the
  backpack's ID (`OpenBag_Combined`).
- The game's own opens go through two globals: `OpenAllBags` for its windows and, in Forever's
  controller interface only, for a spell that targets an item (`CURRENT_SPELL_CAST_CHANGED`, which
  `ContainerFrameCombinedBagsMixin:InitializeGamepad` registers; the game doesn't open the bags for
  one otherwise), and `OpenAllBagsMatchingContext` for retail's enchants and its item upgrade, keystone and soulbind windows
  (`ItemButtonUtil.OpenAndFilterBags`; on Forever `ShouldOpenBagsForEnchantSelection` is false). The
  player's key bindings, bag bar, controller button and radial menu use `ToggleAllBags`, `ToggleBackpack`
  and `ToggleBag`, which reach the local `OpenAllBagsInternal` and `OpenBag` and pass through neither.
  So a `hooksecurefunc` on each of the two marks an open as the game's, without a list of windows that
  differs per client. These are hooks on global functions, not on a frame's methods: they run after
  the function, set a flag of ours and schedule a run. The run is scheduled there too because
  `OpenAllBags` shows nothing with a bag already open, and the flag has to go all the same, or the
  player's next open wouldn't sort.
- Every open schedules one `ns.Later` run on a frame of ours, so several separate bags opening at
  once give one sort, and the hooks, in the same call stack as the open, have run by then. The run
  clears the flag and stops if it was set, the option is off or the player is in combat. It's the form of
  `ns.Later` that also runs in combat: the plain one would catch up when combat ends, which this
  feature rules out, and `ns.LaterOutsideWindows` wouldn't sort until the bag closed, as the bag is a
  window that has the controller. `C_Container.SortBags` works outside a click or key press in both
  interfaces (in game, 2026-11-07). Blizzard's button plays a sound and its controller menu entry doesn't; this
  plays none. There is no wait between sorts and no check whether the bags changed; add a short
  wait only if a quick reopen turns out to give an error.

Known gaps, both rare, which stay as they are unless they turn out to matter:

- In the controller interface the professions window can open the backpack to point at a reagent
  (`OpenBagTo`, `OpenBackpack`), which passes through neither global, so a sort runs there and can
  move the item it points at.
- `ContainerFrame.OpenBag` comes with every show, not only an open. Swapping a bag with the combined
  bag open reopens it (`ContainerFrameSettingsManager:CheckReopenBags`, `OpenBag`), and showing the
  interface again with the bags open (Alt+Z) should show it too, so those sort as well.

Set marks (`Features/SetMarks.lua`) draw an equipment set's icon on the item buttons of the bags and the
bank. They come from the UI source (Forever 1.60.1.71091, retail's live branch), not yet from the game,
and stay taint-safe this way:

- A mark is textures and a font string of ours, made on the button once and kept in a table of ours by
  button. No field is written on a button, no method or script hooked, and its own textures are left
  alone. It isn't a frame: a `CreateFrame` inside an open controller window makes the controller cursor
  refresh, which the game refuses to addon code in combat. Nothing of ours takes the mouse.
- The buttons are found by reading: `ContainerFrameCombinedBags` and each of
  `ContainerFrameContainer.ContainerFrames` keep theirs in `Items` (both interfaces), the bank panel's
  pool lists its active ones. Each says its bag and slot through its own getters, which only read.
- `C_EquipmentSet.GetItemLocations` gives a set's items as packed locations, and
  `EquipmentManager_GetLocationData` unpacks one, bank bags with their container numbers. Worn items and
  the special values (-1 missing, 0 empty, 1 ignored) have no bag there and drop out. Names aren't
  compared, so of two copies only the set's own is marked.
- The map from places to sets is read when a refresh first meets a button and something changed since.
- Refreshes go through one `ns.Later` key that also runs in combat, as item buttons are plain
  `ItemButton`s; a button that is protected in combat, or won't say, waits for combat to end. Asked for
  by the bag-open callback, bag updates, worn equipment, sets, the bank opening, its tabs changing,
  and the options. Forever's bank pages announce themselves with `BankPanelMixin.PageInfoChanged` on
  `EventRegistry`. Retail's bank doesn't, so its tabs are heard through the panel's own registry
  (`NewBankTabSelected`; `CallbackRegistryMixin`, whose `RegisterCallback` has a taint barrier).
- Collapsing a bag in the controller interface calls `ContainerFrame_GenerateFrame` on the open frame,
  which hands out its pooled buttons anew and announces nothing. A hook on that global function schedules
  a refresh; it's installed the first time the option is on.
- Draw order: OVERLAY sublevel 3, above the icon's border (0), the upgrade arrow (1) and the stack count
  (ARTWORK), below the search shade (4), so a mark dims with its item. The junk coin (5, at a merchant)
  is above the shade, so top left it is drawn over the mark.
- Off, no event or callback is registered, and the hook returns at once.

Junk selling (`Features/Merchant.lua`, a frame after `MERCHANT_SHOW`, with the repairs before it):
the frame's wait is for addons that log what's sold and repaired. TSM's ledger records a sale in a
`hooksecurefunc` on `C_Container.UseContainerItem` only while its own flag says the merchant is open,
which it sets on `PLAYER_INTERACTION_MANAGER_FRAME_SHOW`, and it reads the gold for the repair bill
then. Selling right in `MERCHANT_SHOW` left the Junk list's sales out of TSM in game (reported
2026-12-02). `MERCHANT_CLOSED` before that frame cancels both. `SellAllJunkItems` has no hook, so the
grey items sold that way don't reach TSM, as with the game's own Sell All Junk button. Junk is every grey item plus every item
on the Junk list (`QoLDB.junkList`, item IDs, account-wide; not an option, so a page's Defaults leaves
it alone), matched by item ID at any quality, and never an item in an equipment set or in a bag the
player excluded from junk selling (`GetBackpackSellJunkDisabled` for the backpack, the `ExcludeJunkSell`
bag flag for the others; Classic Era has neither the first nor the menu, so nothing is excluded there).
Sell-all leaves excluded bags out by itself, so a grey set item in one doesn't rule it out. Grey items still
go in the game's single `C_MerchantFrame.SellAllJunkItems` request where the merchant allows it: it
keeps them easy to buy back and is one request instead of many. That request takes only grey items
and takes no exceptions, so listed items always go one by one with `C_Container.UseContainerItem`,
like right-clicks, after it; and while a grey item is kept for a set (or the merchant turns sell-all
off), the grey items go one by one too. A listed item in a set doesn't stop sell-all, which wouldn't
touch it.

The server sells only so many stacks at once: 33 went in as one sell-all on Forever and about 20 sold.
Blizzard's UI code names no limit, and whether it belongs to sell-all, to single sales or to both isn't
known, so the code doesn't rely on the number. The visit's junk is decided once, when selling starts.
Sell-all goes out with the first batch; everything else goes in batches of `BATCH_SIZE` (10). A stack
counts as sold once its slot no longer holds its item ID (so does one the player moves away; it isn't
followed), and then leaves the sale for good, so one bought back is kept. The bags are checked on
`BAG_UPDATE_DELAYED`: once a whole batch is gone the next one goes out. Otherwise what's left is asked
for again `CHECK_SECONDS` (1) after the batch, if its slot still has the item, unlocked, in no set and
no excluded bag. A stack whose size changed is left for the next visit: something bought back or looted
may have gone onto it. After `MAX_TRIES` (3) batches in a row that sold nothing it gives up. Only the timer
gives up, so unrelated bag changes don't use up the tries. The stacks asked for go to the back of the
queue, so a few that never sell don't hold up the rest. Sell-all is sent only once a visit: again, it
would also take a grey item just bought back. The chat line comes at the end and counts what really
sold; a second one says how many didn't sell when it gave up. `MERCHANT_CLOSED` must end the selling: with
no merchant open, `UseContainerItem` uses the item. What the server sells after that isn't counted. The buyback list holds 12. Items whose info isn't
loaded share the wait grey items have (at most a second, `GET_ITEM_INFO_RECEIVED`). Adding is the
module's (`Merchant.AddJunkFromCursor`, like the reminders' list): the cursor's item is checked with
`C_Item.GetItemInfo` (grey or no sell price: a chat line, and it stays on the cursor); an item not
loaded yet is requested and decided once it is, leaving the cursor only if it's still there.

The mail bookmarks are side tabs of ours on `SendMailFrame` (Blizzard shows it only on the Send Mail
tab, so the tabs come and go with it), made from `LargeSideTabButtonTemplate`, the template of
Forever's own side tabs (Collections, Inspect, Group Finder; its `common-sidetab` art has `-c60`
versions in Forever's client). A tab is 55 high, so six fit along the mail frame (424) below its
title bar; the first starts 60 below the frame's top right, as the Group Finder's do, each next one
2 below. Each is made without a parent and parented afterwards (SmartNavigation's `CreateFrame`
hook), and its icon is the `classicon-<class>` atlas (what `GetClassAtlas` gives, square class
portraits) of a character QoL has seen log in (`QoLDB.characters`, name and normalized realm in
lower case), else `Interface\MailFrame\Mail-Icon`, the mail frame's portrait. On Forever every
character has a surname and first names repeat (two characters can both be Scoopz), and
`UnitName` gives the surname as its second value, where retail gives the realm. So with
`RegionalUniqueNamesEnabled()` the player's name is both with a space between, as the game's
`NameUtil.FormatUnitNameForDisplay` writes it and as To takes it (a mail to Scoopz Scoopzi went
out, 2026-10-14); the first name alone matched no
bookmark (seen in game 2026-10-14). Names are compared with their spaces trimmed and runs of them
made one. The template's mixin
writes its own fields on our frame (the tooltip text, the icon's pressed offset) and shows
`tooltipText` on hover. A left click (`SetCustomOnMouseUpHandler`, let go over the tab) puts the
name in To with `SendMailNameEditBox:SetText` and gives `SendMailSubjectEditBox` the keyboard, the
widget methods the game's own Reply and the To box's Enter use, from `ns.Later` (in combat too: the
boxes aren't protected). `SetText` runs the box's `OnTextChanged` (autocomplete, which does nothing
for text that wasn't typed, and `SendMailFrame_CanSend`) from our call. Nothing on the mail frame is
hooked or written. `OpenMailFrame` sits 46 right of the mail frame (`MailFrame.xml`), so a letter
left open covers the tabs' right edge, mostly their transparent part.

The first tab is placed against `MailFrame`'s top right, not `SendMailFrame`'s: on Forever and
retail the Send Mail frame fills the mail frame, so it's the same place, but Classic Era's
(`Classic/MailFrame.xml`) is its old 384×512 art frame anchored top left inside a mail frame 338
wide (`ButtonFrameTemplate`), and against it the tabs hung 46 off the edge. Classic Era (1.15) also
has no `LargeSideTabButtonTemplate` (its Cooldown Viewer inherits it, but nothing there defines it),
so `CreateFrame` with it was an error each time a bookmark was saved. Where
`C_XMLUtil.GetTemplateInfo` doesn't know it, a tab is Classic Era's spell book side tab,
`SpellBookSkillLineTabTemplate` (a CheckButton, 32×32, in `Vanilla/SpellBookFrame.xml`, which
`Blizzard_UIPanels_Game` loads at startup): its icon is its `NormalTexture`, sized by the template
(the element is empty, so the mail icon is set with `SetNormalTexture` before `GetNormalTexture`),
its OnClick (the spell book's `SpellBookSkillLineTab_OnClick`) is replaced by ours on our frame,
which unchecks it and fills in To, and it shows `tooltip` on hover. The tabs are 17 apart, as the
spell book spaces them. The `classicon-<class>` atlases are in Classic Era too.
