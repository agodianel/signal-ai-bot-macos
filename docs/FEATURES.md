# Features

## Private assistant

Message the bot from an account you allowed.

| Write | What happens |
|---|---|
| "What changed in the EU battery rules this month?" | Searches the web and answers with links |
| "Remind me every Monday at 9 to send the report" | Sets a reminder |
| "Find the budget file and send it to me" | Looks in the folders you allowed |
| "Make a PDF summary of this" with a file | Reads the file and sends back a new one (Claude only) |
| "Send me a picture of this page" with a link | Opens the page and sends a screenshot |
| "Tell me when applications open on" and a link | Checks the page every 3 hours |
| "Add lunch with Robin on Friday at 13:00" | Asks for a YES, then adds it to your calendar |
| "Work out 18 months of rent with a 3% rise in Python" | Shows the exact command, asks for a YES, runs it in the sandbox |
| "stop" | Ends the current task |
| "new chat" | Starts over |

**What it asks first:** every command, new calendar events, web pages you didn't write or it didn't find itself, and someone else's look at your files or calendar. Without an answer in 10 minutes, it isn't done.

## Notes and tracker

| Write | What happens |
|---|---|
| "Remember that the spare key is at reception" | Saves a note |
| "Where is the spare key?" | Finds it |
| "I met Jordan, wants our deck, remind me in two weeks" | Saves the contact and a follow-up |
| "Track the Clean Energy call, closes 14 March, we still need the budget" | Adds an application |

You get a message 14, 7, 3 and 1 days before a deadline, on the day, and when nothing has changed for a week. In the chat each person reaches only their own records. Whoever uses the Mac sees everyone's in the app.

## Answers in groups

Turn on a group, then tag the bot with a Signal mention or by typing `@signal-bot`.

- It replies to the message that tagged it, with sources.
- It reads only that message and its files. You can also let it read the one message being replied to. It never reads the history.
- Each group has a daily limit.
- Questions sent while the bot is offline are answered when it's back, unless they're more than a week old.
- It answers in writing. "Answer by voice" or "answer by audio" in the message gets a voice message instead.

## Topic groups

Describe a topic, choose a group or create one, and set a schedule. The bot searches, checks that the links work, skips what it already posted, and posts up to 3, 5 or 10 links. **Search Now** shows the results first and posts nothing until you say so.

For open calls it can also:

- score how well each call fits your startup, from 0 to 100, with a reason
- remind the group a week and a day before a call closes

The group sees the score and the reason, never your profile.

## My startup

Describe your company once. In your private chat, write "draft an application for" and a link. You get a Word document with gaps clearly marked. Nothing is ever submitted.

## Daily briefing

Events, reminders, new calls, closing dates and news in one message, also as a voice message if you like. If the bot is offline at that time, the briefing arrives when it's back.

## Voice

- Voice messages become text on your Mac.
- In private chats, answers can be spoken when you send a voice message, always, or only when you ask.
- Links, and anything beyond about two minutes, are sent in writing.
- Qwen3-TTS speaks English, Italian, Spanish, French, German, Portuguese, Russian, Chinese, Japanese and Korean. Other languages use the Mac's own voices.

## What each AI can do

| | Claude | Other AI |
|---|---|---|
| Private assistant | Yes | Yes, with a model that supports tools |
| Answers in groups | Yes | Yes |
| Web search | Built in | With a Tavily or Brave key |
| Read files | Yes | Text, PDF and Word; pictures if the model can see them |
| Make files | Yes | No |
| Topic groups and fit scores | Yes | No |
