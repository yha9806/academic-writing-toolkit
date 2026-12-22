# Academic Writing Project

<!-- GENERATED FROM CLAUDE.md — do not edit. Run `make sync` after editing CLAUDE.md. -->

This file provides instructions for AI coding agents working in this repository.

## Skill Discovery
Project skills are directories under `.agents/skills/`, each with `SKILL.md`,
linked to canonical sources in `.claude/skills/`. A text file containing a link
target is not a usable skill. Run `node scripts/setup.mjs` after cloning; on
Windows it creates ignored `awt-local-*` junction aliases when Git flattens
symlinks. `node scripts/setup.mjs doctor` checks actual link targets. Resolve a
selected skill's directory link before following relative resource paths.

## Project Overview
This project uses the academic-writing-toolkit skills for structured research and thesis writing.

## Directories
- Chapters: `chapters/`
- Literature PDFs: `literature/`
- Reading notes: `literature/reading_notes/`
- Export output: `final_output/`

## Targets
- Total word count target: 80,000
- Per-chapter targets: edit the table below

| Chapter | Title | Target Words |
|---------|-------|-------------|
| Ch1 | Introduction | 5,000 |
| Ch2 | Background | 10,000 |
| Ch3 | Framework | 12,000 |
| Ch4 | Methodology | 8,000 |
| Ch5 | Results | 15,000 |
| Ch6 | Discussion | 12,000 |
| Ch7 | Practice | 8,000 |
| Ch8 | Conclusion | 5,000 |

## Reading Constraints
- Max pages per read invocation: 15
- Max pages per conversation: 90
- Always complete reading notes before modifying chapters

## Writing Principles
- Read first, write later — finish reading notes before editing chapters
- Each source must have an independent notes file in `literature/reading_notes/`
- Use British English for thesis text
- Notes files follow the standardised format (see `literature/reading_notes/_template_NOTES.md`)
- Judge every change against the whole manuscript — text, supplement, experiments, results and data — not the passage alone — each proposal carries a whole-paper consistency section (`references/whole-paper-section.md`, checked by `/audit` W)

## Citation
- Citation style: harvard
