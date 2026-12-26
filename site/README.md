# The Enlarger website

https://a-katsarov.github.io/enlarger/

- `src/en/`: the words of the pages. `src/static/`: the style sheet, the script, the fonts and the pictures.
- `src/build.py`: makes the site in `public/`. It needs only Python.
- `src/data.json`: the numbers, gathered by `src/collect.py`.
- `src/science.json`: the curves, the papers, what is known about each film and whom to thank, gathered by `src/science.py`.
  `src/charts.py` draws the charts from it, and `src/static/charts.js` reads their values out under the pointer.
  `src/static/papers.js` moves the cut between two pictures and changes what the papers are compared with.
- `src/en/sources.json`: every source, what kind it is and what we took from it. `src/en/papers.json`: the makers' sheets of the
  papers. `src/scan_names.json`: the names and licences of the photographers on Flickr.
- `public/`: the built site. Everything in it is generated, so it is not in Git here and can be deleted. It is
  published from the branch `site`.

## Build it

After a change of the words, the style or the pages:

    python3 site/src/build.py
    python3 -m http.server 8790 --bind 127.0.0.1 --directory site/public

After new grain measurements, or if `public/img/tiles/` is gone:

    MF_SITE_RUNS=<run folder>:<newer run folder> python3 site/src/collect.py
    python3 site/src/build.py

After a change of the core's data (films, papers, tables) or a film's full analysis:

    core/tools/build_host.sh
    python3 site/src/science.py
    MF_SITE_PHOTOS=<RAW for black and white>:<RAW for colour> python3 site/src/science.py     # and the photos on the papers

The two photographs on the papers are our own, with nobody in them. Their RAW files are not in Git.

Films and papers are always "similar to" the products they name, never copies of them: the caption over a name is
`like()` in `build.py`, and in a sentence it is "like Kodak Portra 400".

The small pieces of grain are cut from the measuring runs ([how they are made](../desktop/filmcheck/grain/README.md)).
Those runs, and the scans, are not in Git, so the pages can be built from this repository alone only while the pieces are
there. They can also be taken from `img/tiles/` in the branch `site`.

Before it writes anything, `collect.py` checks that each scan may be shown, and asks for a look at every piece it has
not seen. The rules are at the top of the file. Those who sent us scans and what they agreed to are in
`src/contributors.json`.

## Publish it

    site/src/publish.sh

It checks `public/`, makes a repository with one commit in a temporary folder and prints the push command. It never
pushes. The branch `site` is replaced each time and never merged. GitHub Pages serves it from the root
of that branch, a minute or two after the push.
