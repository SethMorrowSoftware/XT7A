# Damaged stack files

Input for `tests/smoke/damaged-stacks.lc`, which the server engine runs in
CI. They are OXT-Beyond's (its `tests/lcs-input-files/damaged-stacks`): a
mutation fuzzer changed small stacks of LiveCode's IDE at random, and each
is its stack with only the change that crashed the engine. Like the IDE
stacks they were made from, they are under the GPL. The fixes are
OXT-Beyond's too, ported to XT7-A's engine (`engine/src/objectpropsets.cpp`,
`object.cpp`, `objectstream.cpp`, `cdata.cpp` and `mcio.cpp`).

| File | The damage | OXT Lite 7 | Now |
| --- | --- | --- | --- |
| `card-id-with-the-compact-bit.rev` | a card id with its top bit set, which marks compact field text in old stacks | crashed (strtok from no string) | opens, that field empty |
| `effects-on-a-stack.rev` | a stack given bitmap effects and a layerMode, which only a control has | crashed (written over the stack's substacks) | refused as corrupted |
| `named-set-first.rev` | a card's named custom property set without the set with no name | crashed (went on through nil) | opens |
| `set-index-past-the-end.livecode` | a custom property set index of 1,836,077,923 | used memory until it was killed | refused as corrupted |
| `unreadable-array-key.livecode` | an array key 2 GB long | refused as corrupted where 2 GB could be had; crashed where it could not (the 32-bit Windows engine, or Linux with its address space limited) | refused as corrupted, before memory is asked for |

The IDE stacks two of them were made from, `revprinterchooser.rev` and
`revrestore.livecode`, open as before; so do all 153 stacks of the IDE
(compared before and after the fixes on Linux x86_64: the same cards,
controls, custom property sets, custom keys, field text and scripts).
