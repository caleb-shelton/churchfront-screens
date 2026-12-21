# Bible translations

Autopresenter Screens ships only the King James Version (public domain in most countries; UK Crown rights still apply). Other translations, including the New International Version (NIV®), are never bundled and are never downloaded by the app.

## On-slide credit (KJV and NIV)

Every scripture slide ends with the same attribution pattern the built-in KJV already uses:

```
<verse text>
<reference> <credit>
```

Examples:

- KJV: `John 3:16 KJV`
- NIV (when the imported file carries a copyright line, or the abbreviation is NIV): `John 3:16 NIV®`

That is the same place on the slide as the KJV credit. Do not remove it. When the imported JSON includes a `copyright` field, the first slide's notes also carry that full notice for operators and stage displays.

Optional JSON fields:

| Field | Purpose |
|---|---|
| `abbreviation` | Short id (NIV, ESV, …) and default credit |
| `slideCredit` | Override the on-slide credit if your license needs an exact string |
| `copyright` | Full publisher notice; stored in first-slide notes |

## How to add NIV (licensed path)

NIV text is copyright Biblica, Inc. A free automated download of the full NIV for offline projection is not something this app performs. Prefer a path your church can license:

1. **Church / nonprofit permission** - Review [Biblica Permissions](https://www.biblica.com/permissions/) and [Terms of Use](https://www.biblica.com/terms-of-use/). Quoting up to 500 verses for non-commercial church materials has limits (no complete book, under 25% of the work). A full offline Bible in software generally needs written permission or a publishing license for a registered legal entity. In the UK / EU, commercial print NIV contacts go through Hodder & Stoughton; other uses still go through Biblica.
2. **API.Bible / YouVersion Express Licensing** - Biblica points non-commercial apps without AI/ML features at [api.bible](https://scripture.api.bible/) and [YouVersion's platform](https://platform.youversion.com/) for Express Licensing. That path is online/API oriented. This fork has a Claude connector, so Express Licensing for AI-enabled products may not apply; check Biblica's AI policy before relying on it. Do not scrape API.Bible or YouVersion into a local file unless your agreement allows offline copies.
3. **Purchase / licensed file** - Obtain a Bible file your church is allowed to keep offline (often Zefania, OSIS, OpenSong Bible XML, or the JSON shape below) from a vendor or rights holder who licenses church presentation use. Place that file in the library; do not paste verses into the repository or into chat for the agent to commit.

### Import steps

1. Open **Bible…** (Shift-Command-B) and choose **Import…**, or copy a file into `<library>/Bibles/`.
2. Supported formats: app JSON (below), Zefania XML, OSIS XML, OpenSong Bible XML, Beblia XML.
3. The importer writes `<library>/Bibles/<ABBREVIATION>.json` and selects that translation.
4. Scripture slides and the `bible` text command use the selected translation. Pick another from the Bible sheet menu.

### Library JSON shape

```json
{
  "translation": "New International Version",
  "abbreviation": "NIV",
  "slideCredit": "NIV®",
  "copyright": "Scripture taken from the Holy Bible, NEW INTERNATIONAL VERSION®, NIV® Copyright © 1973, 1978, 1984, 2011 by Biblica, Inc.® Used by permission. All rights reserved worldwide.",
  "books": [
    {
      "name": "Genesis",
      "chapters": [
        ["verse 1 text", "verse 2 text"]
      ]
    }
  ]
}
```

Do not commit real NIV verse text to this repository. Tests use only synthetic public-domain-style fixtures.

## UK note on KJV

The bundled KJV is public domain in most countries. In the United Kingdom, rights are vested in the Crown and administered by Cambridge University Press. Check those terms before redistributing the app with KJV in the UK.
