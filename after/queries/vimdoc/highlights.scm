;; extends

((word) @tasklist.green
 (#any-of? @tasklist.green 
   "done:"
   "next:"
   "note:"
   "doing:"
   "hint:"
   "info:"
  ))

((word) @tasklist.yellow
 (#any-of? @tasklist.yellow
   "todo:"
	 "draft:"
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
