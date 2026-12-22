#!/bin/zsh
# Makes the recordings SpeechClipTests checks: computer voices saying each line, as NN.wav, with
# the text that should be inserted in NN.txt. Usage: make-speech-clips.sh <folder>
set -e
folder=${1:?usage: make-speech-clips.sh <folder>}
mkdir -p "$folder"
number=0
while IFS='|' read -r spoken expected; do
  number=$((number + 1))
  name=$(printf '%02d' $number)
  voice=Samantha
  [ $((number % 2)) = 0 ] && voice=Daniel
  say -v $voice --file-format=WAVE --data-format=LEI16@16000 -o "$folder/$name.wav" "$spoken" </dev/null
  print -r -- "${expected:-$spoken}" > "$folder/$name.txt"
done <<'LINES'
Um, let's meet on Tuesday, no wait, Wednesday at the coffee shop.|Let's meet on Wednesday at the coffee shop.
Can you send me the report by Friday? Actually, make that Thursday.|Can you send me the report by Thursday?
My flight lands at 7 15, sorry, 7 50 on Thursday, so can you pick me up around 8 30?|My flight lands at 7.50 on Thursday, so can you pick me up around 8.30?
Remind me to email Tom. Scratch that. Remind me to call Tom.|Remind me to call Tom.
What time does the store close tonight?
Tell me a joke about cats.
I actually think it's fine, sorry for the trouble.
I talked to the landlord and he said the repair guy is coming on Thursday, I mean Friday morning between nine and eleven, so someone needs to be home.|I talked to the landlord and he said the repair guy is coming on Friday morning between 9 and 11, so someone needs to be home.
He told me no, tea is fine.
I asked if she wanted coffee and she said no, tea is fine for me in the evening.
LINES
echo "$number clips in $folder"
