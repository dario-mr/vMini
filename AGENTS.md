# Agents instructions

- follow the Single Responsibility Principle; avoid cramming too much functionality into too few
  files
- add new files to `project.pbxproj` so Xcode builds them properly
- add comments sparingly: only high-signal ones, where complex logic or a deliberate decision is not
  evident from the code; never restate what the code already says
- do not add "Co-Authored-By" to commit messages
- never add backward-compatibility shims, flags, or special cases
