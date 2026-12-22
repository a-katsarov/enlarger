# Help measure real film grain

Enlarger has 68 films. To make each one's grain match the real film, we measure the grain in scans of real negatives
and slides, and tune the film's profile until our result measures the same. So far we have scans for 51 of them. Grain changes with tone:
it is stronger, larger or softer in the shadows than in the highlights. So we need even areas in dark, mid and light
tones, and from more than one photographer and scanner, because one scan alone also carries its scanner's own look.

We do not have enough yet. [status.md](status.md) ranks the films by how much they need new scans, and shows which
tones each one is missing. Some tones of a film are not checked against a scan yet: where a film's grain comes from
the scans, it is carried over into those tones from the nearest measured tone until a scan arrives. Films at the top of that list help most, but a good scan of any of them is welcome.

## What makes a scan useful

A scan is useful when it shows the grain as the film made it. Please send it only if it meets these requirements.

**The film**
- One of the films in [status.md](status.md), shot and developed normally. Push or pull is fine; please tell us.
- Any format (35 mm, 120, sheet).

**The scanner**
- A dedicated film scanner (Nikon Coolscan, Plustek, Hasselblad/Imacon Flextight, a drum scanner, or similar), or a
  camera with a macro lens.
- At least **2400 ppi** of real optical resolution: for a 35 mm frame, at least about 3400 pixels on the long side.
- In focus on the grain. A scan where the grain looks blurred cannot be used.

**No processing**
- No noise or grain reduction, no Digital ICE or other dust removal (it softens the grain), no extra sharpening.
- No resizing and no cropping: the file at the scanner's own pixel size.
- No edits after the scan (curves, contrast, clarity, filters). The scanner's own negative inversion is fine.

**The file**
- 16-bit TIFF is best; 8-bit TIFF or PNG is fine. JPEG only at the highest quality.
- Not a photo from social media or a website: those are resized and compressed.

**What is in the picture**
- Large even areas: clear sky, a plain wall, deep shadow, an out-of-focus background. They should be smooth, with no
  texture of their own.
- Frames whose even areas cover dark, mid and light tones help most. Check [status.md](status.md) for the tones a
  film still needs.
- Please avoid frames with recognisable people.

## What to tell us

- The film, format and the ISO you rated it at.
- The developer, dilution and time, or the lab's name.
- The scanner, the scanning software and its settings: ppi, bit depth, and whether any of the corrections above were on.
- The name you would like to be credited with, if any.

## How to send it

1. Upload the files to a share you control (Google Drive, Dropbox, WeTransfer or similar). The files are too large
   to attach on GitHub.
2. Open an issue with the **Film scan for grain measuring** form
   ([new issue](https://github.com/a-katsarov/enlarger/issues/new?template=film-scan.yml)) and paste the link and the
   details above. No GitHub account? Send the same by email to enlarger@katsarov.org, and say whether we may show
   small crops or whole frames of your scans.
3. **Issues are public, and so is the link in yours: anyone can open it while it is shared.** We answer in the
   issue as soon as we have downloaded the files. Then stop sharing them (or delete the share), and the link leads
   nowhere. Send only frames you are happy for others to see in that time.

You keep the copyright of your scans. By sending them, you agree that we use them to measure the film's grain. We do
not publish your scans or crops of them unless you allow it. The form has two optional boxes, and you can tick either,
both or none:

- **Small crops:** even patches of grain, a few millimetres wide on the film, shown on the Enlarger website beside
  Enlarger's grain.
- **Whole frames:** your scan shown beside the same scene developed in Enlarger. For this we also need the digital RAW
  file of the scene.

They are shown with your credit, if you want one. If you change your mind, comment in your issue or write to
enlarger@katsarov.org, and we take them down.

Whatever you choose, this repository publishes only:

- [registry.json](../../desktop/filmcheck/grain/registry.json): every scan we use, with its source and your credit, and
  the position, size and tone of each area we measured;
- [status.md](status.md): how many areas and scans each film has in each tone.

## What happens to your scan

1. **Quality check.** We look for signs of noise reduction, resizing, over-sharpening, heavy compression or edited
   tones. A scan that shows them is set aside, and we tell you why.
2. **Sampling.** A window slides freely over the whole scan and picks the cleanest even areas in each tone, away from
   dust, hairs and edges.
3. **The film's fingerprint.** For each film and tone, we measure how strong the grain is at each size and how its
   values are spread. For colour films we also measure how much of the grain the three colours share. Each value is
   averaged over all the good scans, each scan counting the same, so no single scanner decides it.
4. **Tuning.** Enlarger makes its grain from this fingerprint. The strength per tone and each size's share are
   tuned automatically, over several rounds, until our result measures like the scans.
5. **Checking.** Our result and each area of the scans are compared on 21 factors:
   - grain strength, size, coarseness and softness;
   - clumping and the balance of bright and dark grain;
   - mottle;
   - isolated specks and how sharp the grain's edges are;
   - how much of the area the clumps cover, and the bright and dark peaks and areas;
   - how the grain spreads over sizes, and how its local contrast varies;
   - the shape of its spectrum and its apparent size;
   - for colour films, the colour grain's strength and size, and how closely it follows the clumps.

   The new grain goes into Enlarger only if it measures at least as close to the scans as the old one. How far good
   scans of the same film differ from each other is the closest we can aim for.
6. **Results.** [status.md](status.md) is updated, and your scan is listed with your credit in
   [registry.json](../../desktop/filmcheck/grain/registry.json).
