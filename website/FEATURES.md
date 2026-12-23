Feature | How to reach it | Verification
--- | --- | ---
Download | Windows links in the header and hero | Playwright checks both download buttons without JavaScript and verifies installer selection across releases
Screen tour | Select a planner screen and expand it | Playwright checks loading, arrow navigation, scroll locking and closing
FAQ | Open and close a question by clicking or pressing Enter | Playwright checks answer height midway through opening and closing, plus instant expansion with reduced motion on desktop and mobile
Hero video | Scroll on screens at least 1024 × 640 CSS pixels with motion enabled | Playwright checks desktop seeking and skipping, reduced motion, and no MP4 downloads on phones in either orientation
Search and AI discovery | Follow the Wraeforge guides below the screen tour | Playwright checks sitemap coverage, crawler rules, canonical links, social metadata, software schema, static content without scripts and navigation on desktop and mobile
Ko-fi tips | Click Leave a tip below the homepage FAQ | Playwright checks that nothing loads from Ko-fi before the click, that the panel address and fallback link are right, and page width on desktop and mobile
Legal pages | Follow Impressum or Privacy in the footer of any page | Playwright checks the footer links, contact details, both languages and page width on desktop and mobile
