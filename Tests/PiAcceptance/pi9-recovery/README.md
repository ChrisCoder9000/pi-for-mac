# Offline backup and recovery rehearsal

Run `bash Tests/PiAcceptance/pi9-recovery/run.sh` from the extracted Pi source directory on macOS with Xcode. The fixture uses temporary profiles, a local folder and synthetic records. No cloud provider, browser, existing profile, system clipboard or account is required. The driver creates and removes its own directory under build.

The source combines two Spaces on two profiles. The sender publishes a single folder through Pi’s selected sync writer. The test validates manifest version, file contents and identity order. The receiver opens records with Pi’s reader and document restore actions. One process deliberately exits with status 91 after a complete Note write. The next process inspects the result and manually continues. An independent process reopens the documents and exercises an additional copy. Two more launches restore the sidebar and perform sidebar undo.

## Inventory

The fixture compares these expected counts against each review. Rows on different surfaces overlap and should not be totaled.

| Surface | Chosen records | Expected result |
|---|---|---|
| Selected folder | Two Spaces with two distinct profiles | Two ordered Spaces, five web links, two archive records, one keyboard override, two Notes, one Easel, one visual Boost and the version manifest in eight files |
| Selected folder with Travel removed | One Space | Three pages, one profile, one Note and one archive record |
| Import review | Two profile lists mentioning the same Favorite, four web tabs, two unsupported records and two archive entries | Ten displayed links including one repeated Favorite, two unsupported entries and one preexisting archive record |
| Explicit profile exclusion | One Space and one profile | Five rows, one site mapping and one search choice |
| Preferences and routing | A width, one switch, two habits, two search choices, two rules and two site mappings | Preserve false, omit the grant, keep one resolved rule, retain both profile choices until the profile is excluded |
| Ranking and history | One pick and three synthetic URL rows in each profile | One typed and two visited URLs per profile. The third is hidden |
| Shortcuts | One explicit clear and one unavailable extension action | Keep only the explicit clear |
| Windows | Two regular, one private and one blank | Two ready. Removing a destination flags it as missing |
| Media | Original, duplicate, private, missing and remote references | Four rows and one private exclusion |
| Portable bookmark source | Two web links and one file link | Two accepted, one excluded |
| Documents | Two Notes sharing a title, one image Easel, one styled Boost | Fresh IDs, original PNG, disabled appearance and no executable Boost code |

The import review receives additional synthetic source data that a portable Pi Space file does not describe. The test uses production review models for links, profiles, preferences, routing, history, extensions, media and windows. It checks extension selection only. It never requests credentials, installs an extension, contacts a site or starts a real sign-in flow.

A successful exit means the tested safety assertions passed. Lines beginning with `GAP` identify incomplete product behavior. These tests use separate readers, a command catalog adapter and a document storage bridge. They cannot establish a single integrated preview, automatic resumption, rollback across all categories or equivalent behavior during a mid-write failure. The original snapshot is compared byte for byte after the restart sequence.
