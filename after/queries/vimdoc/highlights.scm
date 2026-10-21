;; extends

((word) @tasklist.green
 (#any-of? @tasklist.green 
   "todo:"
   "next:"
   "note:"
   "doing:"
   "hint:"
   "info:"
  ))

((word) @tasklist.yellow
 (#any-of? @tasklist.yellow
   "later:"
   "halt:"
   "warn:"
   "warning:"
  ))

((word) @tasklist.red
 (#any-of? @tasklist.red
   "deprecate:"
   "bug:"
   "urgent:"
   "error:"
   "fixme:"
  ))
