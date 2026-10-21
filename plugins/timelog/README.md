# timelog

The timelog dashboard for Neovim, drawn with [volt](https://github.com/NvChad/volt).

`:Stats` opens a tab with the numbers at the top and `log.txt` underneath, so an entry can be
written straight under the figures it moves. `d`, `w` and `m` switch between the day, the week and
the month. `r` reads everything again and `q` closes. The tabs take a mouse click as well.

`:Report [day|week|month] [date]` prints what would be sent to the server, and `:Submit` sends it
after asking. Entries themselves are written in the log buffer under the dashboard, where the
completion offers the tasks.

## The files it reads

All of them live under `$LOGS_HOME`.

- `log.txt` is the log. A line is a stamp, a colon and a space, then the entry, and the time is
  the moment the entry ended:

      2026-09-13 19:11 +0530: office: cool: 1234: fix the crash

  The first piece of an entry is its category, which is a key of `tasks.lua`. What follows is the
  chain of tasks under it and then whatever text the entry carries. An entry holding two asterisks
  is slacking and one holding three is left out altogether.

- `tasks.lua` maps a category to the tasks under it. It is what the completion offers while an entry
  is being written, in a buffer holding any `.txt` file under `$LOGS_HOME`. A category whose list is
  empty stands on its own, which is how a task belonging under nothing is written:

      return {
         office = { "cool: tiles", "cool: jsdialog" },
         chores = { "bath", "admin" },
         travel = {},
         shopping = {},
      }

  That gives `travel: to the airport` as a whole entry, and a budget slot matching `"travel"` tracks
  it like any other.

- `budget.lua` holds the goals and the limits. Copy the one in this directory and edit it there.

- `schedule.lua` holds the shape of an ordinary day, which is what the dashboard reads to say what
  should be happening at this very moment. Copy the one in this directory and edit it there.

- `config.lua` says where a report is submitted. It is the only one with no fallback, so without a
  copy under `$LOGS_HOME` nothing is submitted and everything else works as it did.

While no copy of `budget.lua` or `schedule.lua` exists under `$LOGS_HOME`, the plugin falls back to
the one shipped here.

## What a day scores

A protected slot asks for so many hours, and it can also ask for a `stretch`: the longest single run
of it the day should hold. The two are counted apart, because four hours in one sitting build
something that four hours in eight sittings do not. A capped slot asks for the opposite, and time
taken past the cap comes off the score.

The bars in the activity graph are the score of each of the last fourteen days, green where the day
was good and red where it was not.
