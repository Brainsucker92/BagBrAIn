# BagBrAIn

An inventory addon for WoW 3.3.5a. These are the words for what it does with the
player's items.

## Language

**Rule**:
What the player wants done with an item or a group of items at a bank, guild bank,
vendor or mailbox.
_Avoid_: filter, setting

**Condition**:
What an item must be for a **Rule** to match, for example its quality or its name, or
how many of it the player carries. All conditions of a rule have to match.
_Avoid_: criterion, filter, field

**Request**:
What the player asks for with a command or in the window. It becomes a **Rule**, or is
refused with a reason.
_Avoid_: command, form, order

**Recipient**:
The character a **Rule** or a recommendation mails to. The same name on another realm is a
different person. A recipient is here if the character being played can mail to them.
_Avoid_: alt, friend, target, address

**Quota**:
How many items a **Rule** still has to move. It goes down with every confirmed **Move**,
and also with one whose **Outcome** is unseen.
_Avoid_: budget, remaining, count

**Contents**:
What is in the bags, the bank and the guild bank. For bank and guild bank it is what
BagBrAIn has last seen there, because they can be seen only while they are open.
_Avoid_: cache, snapshot, inventory

**Visit**:
The time a bank, guild bank, vendor or mailbox is open, in which the **Rules** for that
place are carried out.
_Avoid_: session, phase

**Open Tab**:
The one tab of the guild bank that is shown. The player chooses it, and **Rule Jobs** and
**Sorting** change it to get their work done.
_Avoid_: current tab, active tab, selected tab

**Job**:
Something BagBrAIn carries out that moves items: **Sorting**, **Stacking** or a **Rule Job**.
_Avoid_: task, process, operation

**Sorting**:
A **Job** that puts the bags, the bank or one guild bank tab in order.
_Avoid_: cleanup, restacking

**Stacking**:
A **Job** that only merges partial stacks in the bags, the bank or one guild bank tab. In
everything else, such as its **Turn**, it is like **Sorting**.
_Avoid_: merging, compressing

**Rule Job**:
A **Job** that carries out **Rules**: depositing, withdrawing, selling or mailing. For
mail it begins with the question to the player, not with the answer.
_Avoid_: transfer, automation

**Turn**:
The right of one **Job** to move items while the others wait. A **Rule Job** always gets
it before **Sorting**.
_Avoid_: lock, priority, queue

**Move**:
One stack, or part of one, that a **Job** has sent on its way to another place.
_Avoid_: step, action

**Outcome**:
What became of a **Move**: confirmed, refused if the items are still where they were, or
unseen if the server has not answered and nobody can tell.
_Avoid_: result, status, error
