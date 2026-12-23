/// What CPU players say. Every line is written here; seeded dice pick which.
///
/// Each list is for one thing that can happen. A line is a heat and a text:
/// 0 is friendly, 1 is cheeky, 2 is savage. {them} is whoever it is about or
/// said to.
library;

typedef Line = (int heat, String text);

/// Said by a player when something happens to them, or that they saw.
const Map<String, List<Line>> remarks = {
  // Nothing has happened for a while.
  'idle': [
    (0, 'Lovely table this. Very flat.'),
    (0, 'Anyone else hungry?'),
    (0, 'I like the sound the chips make.'),
    (0, 'My grandmother taught me this game.'),
    (0, 'Is it warm in here or is it just my cards?'),
    (0, 'I have a good feeling. I always have a good feeling.'),
    (0, 'Remind me what beats a straight?'),
    (0, 'Quiet tonight.'),
    (0, 'I should have been a dentist.'),
    (0, 'Who shuffled these?'),
    (1, 'I can hear someone thinking. It sounds painful.'),
    (1, 'My poker face is my normal face. It has been a hard life.'),
    (1, 'I read a book about this game. Well, the cover.'),
    (1, 'I am not stalling. I am building atmosphere.'),
    (1, 'If anyone asks, we were at the library.'),
    (1, 'I have been told I have tells. I was not told which.'),
    (1, 'Somebody here is about to make me very happy.'),
    (1, 'My chips are lonely. Send friends.'),
    (1, 'I only play with money I found in your sofa.'),
    (1, 'I dreamed about this hand. In the dream I had better cards.'),
    (2, 'I have seen better play from a fern.'),
    (2, 'Is this the beginners table? Asking for all of you.'),
    (2, 'I could beat this table asleep. I may try.'),
    (2, 'You people make losing look like a hobby.'),
  ],
  // The speaker gives up a hand.
  'fold': [
    (0, 'Not this one.'), (0, 'Too rich for me.'), (0, 'I will sit this out.'), //
    (0, 'Next.'),
    (1, 'Seven-two. Again. We should get a room.'),
    (1, 'I am folding out of pity.'),
    (1, 'These cards were a personal attack.'),
    (1, 'I had it. You will never know.'),
    (2, 'I refuse to win against this. It would be embarrassing.'),
  ],
  // The speaker makes a big bet.
  'bigBet': [
    (0, 'Let us make it interesting.'), (0, 'I believe in this one.'), //
    (1, 'Go on. Look me up.'),
    (1, 'That is not a bet, that is a warning.'),
    (1, 'Careful, those chips bite.'),
    (1, 'I can smell a fold from here.'),
    (1, 'Somebody check on the person to my left.'),
    (2, 'Pay up or go home, I have errands.'),
    (2, 'This is the expensive part of your evening.'),
  ],
  'allIn': [
    (0, 'All of it. Deep breath.'), (0, 'Here goes everything.'), //
    (1, 'All in. Tell my chips I loved them.'),
    (1, 'Everything. Even the lucky one.'),
    (1, 'If this goes wrong I was never here.'),
    (1, 'I have waited all night to say this: all in.'),
    (2, 'All in. Your move, sunshine.'),
    (2, 'Everything I have says you have nothing.'),
  ],
  // The speaker wins after a showdown.
  'win': [
    (0, 'Thank you, thank you.'), (0, 'That was close.'), (0, 'Good hand, everyone.'), //
    (1, 'Come to me, my children.'),
    (1, 'I would like to thank my opponents, without whom this was possible.'),
    (1, 'Stack them neatly, please.'),
    (1, 'I accept tips. That was one.'),
    (1, 'It is called talent. Look it up.'),
    (2, 'Do not feel bad. Some people are just worse.'),
    (2, 'That was not even my good game.'),
  ],
  // The speaker wins because everyone else folded.
  'bluff': [
    (0, 'Nobody? All right then.'), (0, 'I will take it.'), //
    (1, 'You will wonder about that one tonight.'),
    (1, 'Would you like to know what I had? No.'),
    (1, 'Too easy. Suspiciously easy.'),
    (1, 'I had nothing. Or did I. I did not. Or did I.'),
    (2, 'You all folded like garden chairs.'),
    (2, 'I bet with a takeaway menu in my hand.'),
  ],
  // The speaker loses at showdown.
  'lose': [
    (0, 'Well played.'), (0, 'I had to see it.'), (0, 'Fair enough.'), //
    (1, 'I meant to do that.'),
    (1, 'That was a loan.'),
    (1, 'I am playing the long game. The very long game.'),
    (1, 'Deal faster, I am losing momentum.'),
    (2, 'Enjoy it. You will be giving it back.'),
  ],
  // The speaker loses with a strong hand.
  'badBeat': [
    (0, 'Ouch. That one hurt.'), (0, 'What are the odds?'), //
    (1, 'I want to speak to the manager of cards.'),
    (1, 'I did everything right and I am furious.'),
    (1, 'Someone hold me.'),
    (1, 'That hand is going in my memoirs. In the crime section.'),
    (2, 'Luckiest player I have ever had to look at.'),
  ],
  // The person at this device folds.
  'youFold': [
    (0, 'Sensible, {them}.'), (0, 'We will get you next time, {them}.'), //
    (1, 'There goes {them}. We hardly knew you.'),
    (1, '{them} folds. The crowd goes mild.'),
    (1, 'Was it the bet or my face, {them}?'),
    (2, '{them} folds faster than laundry.'),
    (2, 'Brave of you to come, {them}. Less brave of you to play.'),
  ],
  // The person at this device wins.
  'youWin': [
    (0, 'Nice hand, {them}.'), (0, 'Well done, {them}.'), //
    (1, 'Look at {them}, all grown up.'),
    (1, 'Even a stopped clock, {them}.'),
    (1, 'Do not spend it all in one hand, {them}.'),
    (1, 'I let {them} have that one. Morale.'),
    (2, 'Write the date down, {them}. It will not happen again.'),
    (2, 'I have never been so annoyed by a pair of hands.'),
  ],
  // Someone runs out of chips.
  'bust': [
    (0, 'Unlucky, {them}.'), (0, 'You will be back, {them}.'), //
    (1, 'A moment of silence for the chips of {them}.'),
    (1, '{them} has left the economy.'),
    (2, '{them}, the exit is behind you. So is your talent.'),
  ],
  'newHand': [
    (0, 'Good luck, all.'), (0, 'Here we go.'), //
    (1, 'New hand, same me. Sorry.'),
    (1, 'This is the one. I have said that every time.'),
  ],
  // The person at this device takes their time.
  'slow': [
    (0, 'No rush, {them}.'), (0, 'Take your time, {them}.'), //
    (1, 'Should we order food, {them}?'),
    (1, '{them}, the cards will not change if you stare at them.'),
    (1, 'I have aged, {them}.'),
    (2, 'Blink twice if you need help counting, {them}.'),
  ],
  // Figgie: the speaker buys or sells dear, or a round ends.
  'boughtHigh': [
    (0, 'I really wanted that one.'), //
    (1, 'Expensive? It is an investment.'),
    (1, 'Do not ask what I paid. Do not ask why.'),
    (2, 'I know something you do not. Many things.'),
  ],
  'soldHigh': [
    (0, 'Pleasure doing business.'), //
    (1, 'No refunds.'),
    (1, 'I would have taken half.'),
    (2, 'Someone just bought a very pretty nothing.'),
  ],
  'roundWin': [
    (0, 'That went well.'), //
    (1, 'Buy low, sell to {them}.'),
    (1, 'The market has spoken, and it likes me.'),
    (2, 'I counted cards. You counted sheep.'),
  ],
  // Pool: the speaker pots, misses or scratches; someone else does.
  'pot': [
    (0, 'In it goes.'), (0, 'That one was kind to me.'), (0, 'Nicely rolled.'), //
    (1, 'Called it.'),
    (1, 'Pocket, meet ball.'),
    (1, 'I was aiming for that. Probably.'),
    (1, 'Gravity helped.'),
    (2, 'Do not blink, you might miss the rest.'),
    (2, 'That is how it is done.'),
  ],
  'miss': [
    (0, 'Just wide.'), (0, 'I heard it rattle.'), (0, 'Unlucky.'), //
    (1, 'The pocket moved.'),
    (1, 'That table is crooked.'),
    (1, 'I was testing the cushion.'),
    (1, 'My cue needs a word with me.'),
    (2, 'Somebody chalked the wrong end.'),
  ],
  'scratch': [
    (0, 'Oops. The white one.'), (0, 'That ball has a mind of its own.'), //
    (1, 'I meant to give you a gift.'),
    (1, 'The cue ball wanted a holiday.'),
    (1, 'Scratch. It happens to the best of us. Often to me.'),
    (2, 'Enjoy the ball in hand. Do not get used to it.'),
  ],
  'youFoul': [
    (0, 'Ball in hand for me, thank you, {them}.'), //
    (1, 'A gift from {them}. How kind.'),
    (1, 'Careful, {them}. Fouls are habit forming.'),
    (1, 'Thank you for the free move, {them}.'),
    (2, 'Foul, {them}. You make it look easy.'),
  ],
  'youPot': [
    (0, 'Good shot, {them}.'), (0, 'Nicely done, {them}.'), //
    (1, 'Lucky roll, {them}.'),
    (1, 'Even {them} gets one.'),
    (2, 'The table is being generous to you, {them}.'),
  ],
  'roundLose': [
    (0, 'I had the wrong suit all along.'), //
    (1, 'I bought the top. Again.'),
    (1, 'My strategy was sound. The suits were not.'),
    (2, 'Rigged. Obviously rigged.'),
  ],
};

/// Said back to whoever made a remark, by what set it off.
const Map<String, List<Line>> replies = {
  'any': [
    (0, 'Ha! Fair, {them}.'), (0, 'You say that every time, {them}.'), //
    (0, 'Let us just play, {them}.'),
    (1, 'Fascinating, {them}. Tell it to your chips.'),
    (1, 'Did you rehearse that, {them}?'),
    (1, '{them}, your mouth is ahead of your stack.'),
    (1, 'I liked you better when you were folding, {them}.'),
    (1, 'Big words for someone sitting behind that stack, {them}.'),
    (1, 'Shh, {them}. The adults are playing.'),
    (2, '{them}, you bring nothing to this table but a chair.'),
    (2, 'I have had smarter conversations with the deck, {them}.'),
    (2, '{them}, if brains were blinds you could not post.'),
    (2, 'You play like you talk, {them}. Too much and badly.'),
  ],
  'idle': [
    (0, 'You are in good form, {them}.'), //
    (1, 'Nobody asked, {them}.'),
    (1, 'And that is why we do not sit next to you, {them}.'),
    (1, 'Is that a story or a cry for help, {them}?'),
    (2, '{them}, the silence was doing so well.'),
    (2, 'Every table has one, {them}. Thank you for volunteering.'),
  ],
  'fold': [
    (0, 'Wise, {them}.'), //
    (1, 'Again, {them}? Do you have a loyalty card?'),
    (1, 'Good fold, {them}. It is your only move.'),
    (2, '{them} folds. In other news, water is wet.'),
  ],
  'bigBet': [
    (0, 'Feeling brave, {them}?'), //
    (1, 'Who are you trying to scare, {them}? Yourself?'),
    (1, 'Your ear twitches when you bluff, {them}.'),
    (2, 'That is a lot of chips to say please like me, {them}.'),
  ],
  'allIn': [
    (0, 'Good luck, {them}!'), //
    (1, 'Finally, a short goodbye, {them}.'),
    (1, 'Someone call {them} a taxi. Just in case.'),
    (2, 'Bold plan, {them}. Wrong, but bold.'),
  ],
  'win': [
    (0, 'Nicely done, {them}.'), //
    (1, 'Enjoy the loan, {them}.'),
    (1, 'Even you, {them}? Anything is possible.'),
    (2, 'The cards felt sorry for you, {them}.'),
  ],
  'bluff': [
    (0, 'I will never know, will I, {them}?'), //
    (1, 'You had nothing, {them}. I have your number.'),
    (2, 'I would not trust you to tell me the time, {them}.'),
  ],
  'lose': [
    (0, 'Next one is yours, {them}.'), //
    (1, 'Was that the plan, {them}? All of it?'),
    (1, 'Thank you for your generous donation, {them}.'),
    (2, '{them}, have you thought about knitting?'),
  ],
  'badBeat': [
    (0, 'That was rough, {them}. Sorry.'), //
    (1, 'I would cry too, {them}. I would do it quieter.'),
    (2, 'Drink it in, {them}. This is your level.'),
  ],
  'youWin': [
    (0, 'They earned it, {them}.'), //
    (1, 'Do not encourage them, {them}.'),
    (1, 'You are just upset they are better than you, {them}.'),
  ],
  'youFold': [
    (0, 'Leave them alone, {them}.'), //
    (1, 'You folded the last four, {them}.'),
    (2, 'At least they know when to stop, {them}.'),
  ],
  // The first speaker, answered back, has the last word.
  'retort': [
    (0, 'All in good fun, {them}.'), (0, 'You wound me, {them}.'), //
    (1, 'Put your chips where your mouth is, {them}.'),
    (1, 'I will remember that, {them}. I write things down.'),
    (1, 'That was almost clever, {them}.'),
    (2, 'Talk to me when you have a stack, {them}.'),
    (2, 'I would explain it, {them}, but I have no crayons.'),
  ],
  // To something a person wrote.
  'said': [
    (0, 'Ha, good one, {them}.'), (0, 'I hear you, {them}.'), //
    (0, 'Welcome to the conversation, {them}.'),
    (1, 'Bold of you to type with those cards, {them}.'),
    (1, '{them} speaks! Someone write it down.'),
    (1, 'Is that so, {them}? Raise, then.'),
    (1, 'Less typing, more folding, {them}.'),
    (2, '{them}, I have read better on a parking ticket.'),
    (2, 'Cute, {them}. Did you use both thumbs?'),
  ],
  'question': [
    (0, 'Good question, {them}. No idea.'), (0, 'Maybe, {them}. Maybe not.'), //
    (1, 'It will cost you a call to find out, {them}.'),
    (1, 'I would tell you, {them}, but then I would have to raise.'),
    (2, 'Some things are beyond you, {them}. That, for example.'),
  ],
  'nice': [
    (0, 'Thank you, {them}! You are kind.'), (0, 'Cheers, {them}.'), //
    (1, 'Flattery, {them}? It works. Continue.'),
    (1, 'Keep that up, {them}, and I may let you win one.'),
  ],
  'rude': [
    (0, 'Easy, {them}. It is only a game.'), //
    (1, 'Ooh, {them} has teeth.'),
    (1, 'Language, {them}. The deck is listening.'),
    (2, 'That is the best thing you have played all night, {them}.'),
  ],
};
