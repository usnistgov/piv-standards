#!/usr/bin/env node
// Publishes each PDF at a stable URL in the built site.
//
// mystmd copies every linked file into the site's build/ folder under a
// content-hashed name, so the PDF links change with every build. This step
// copies each PDF from _build/pdf to the site root under its own name (e.g.
// Draft-SP.800-73pt2-6.pdf), points every link at that copy, and removes the
// hashed copies.
//
// The hashed copies are found by content, not by name, so this does not depend
// on how mystmd builds the hashed name. Links are rewritten as
// "/build/<hashed name>" -> "/<stable name>", which keeps whatever base URL the
// site was built with.
//
// Usage: node scripts/stable-pdf-links.mjs [site dir] [pdf dir]
//        (defaults: _build/html and _build/pdf)

import fs from 'node:fs';
import path from 'node:path';

const siteDir = path.resolve(process.argv[2] ?? '_build/html');
const pdfDir = path.resolve(process.argv[3] ?? '_build/pdf');
const buildDir = path.join(siteDir, 'build');

if (!fs.existsSync(siteDir)) {
  console.error(`No built site at ${siteDir}`);
  process.exit(1);
}

// The PDFs the site was built with: _build/pdf/<publication>/<name>.pdf
const pdfs = fs.existsSync(pdfDir)
  ? fs
      .readdirSync(pdfDir, { withFileTypes: true })
      .filter((d) => d.isDirectory())
      .flatMap((d) =>
        fs
          .readdirSync(path.join(pdfDir, d.name))
          .filter((f) => f.endsWith('.pdf'))
          .map((f) => path.join(pdfDir, d.name, f)),
      )
  : [];

const hashedPdfs = fs.existsSync(buildDir)
  ? fs.readdirSync(buildDir).filter((f) => f.endsWith('.pdf'))
  : [];

// hashed name in build/ -> stable name at the site root
const renames = new Map();
for (const pdf of pdfs) {
  const stable = path.basename(pdf);
  const content = fs.readFileSync(pdf);
  const copies = hashedPdfs.filter((f) => {
    const candidate = path.join(buildDir, f);
    return fs.statSync(candidate).size === content.length && content.equals(fs.readFileSync(candidate));
  });
  if (copies.length === 0) {
    // Not linked from any page (for example, left over from an earlier build).
    continue;
  }
  if ([...renames.values()].includes(stable)) {
    console.error(`Two PDFs are both named ${stable}; stable names must be unique.`);
    process.exit(1);
  }
  fs.copyFileSync(pdf, path.join(siteDir, stable));
  for (const copy of copies) renames.set(copy, stable);
}

if (renames.size === 0) {
  console.log('Stable PDF links: no PDF is linked from the site; nothing to do.');
  process.exit(0);
}

// Rewrite the links in every page, the same set of files mystmd itself rewrites
// for the base URL.
const counts = new Map([...renames.keys()].map((k) => [k, 0]));
function rewrite(dir) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const file = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      rewrite(file);
      continue;
    }
    if (!['.html', '.js', '.json'].includes(path.extname(file))) continue;
    let data = fs.readFileSync(file, 'utf8');
    let changed = false;
    for (const [hashed, stable] of renames) {
      const parts = data.split(`/build/${hashed}`);
      if (parts.length > 1) {
        data = parts.join(`/${stable}`);
        counts.set(hashed, counts.get(hashed) + parts.length - 1);
        changed = true;
      }
    }
    if (changed) fs.writeFileSync(file, data);
  }
}
rewrite(siteDir);

// public.json lists the files in build/; drop the hashed copies removed below.
const publicList = path.join(siteDir, 'public.json');
if (fs.existsSync(publicList)) {
  const files = JSON.parse(fs.readFileSync(publicList, 'utf8'));
  if (Array.isArray(files)) {
    const kept = files.filter((f) => !renames.has(String(f).replace(/^\//, '')));
    fs.writeFileSync(publicList, JSON.stringify(kept));
  }
}

for (const [hashed, stable] of renames) {
  fs.rmSync(path.join(buildDir, hashed));
  console.log(`Stable PDF link: /${stable} (was build/${hashed}, ${counts.get(hashed)} references)`);
}
