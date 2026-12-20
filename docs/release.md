# Releasing Brushes Quick Look

The app ships free through two channels from one archive: the Mac App Store,
tested first in TestFlight, and a Developer ID signed, notarized DMG on the
product website. `scripts/release.sh` builds both. `README.md` covers the build
requirements.

## One-time setup

1. In App Store Connect, open Business > Agreements and check that the Free
   Apps agreement is active. If a newer Apple Developer Program License
   Agreement waits there, the Account Holder accepts it. No app can be added
   until then.
2. In Business > Agreements > Compliance > Digital Services Act, choose
   "This is a trader account". Enter the address, phone number and email the
   EU App Store will show, verify the email and phone with the codes Apple
   sends, and upload a document that proves the business name and address.
   Apple shows the app in the EU only after it verifies these details.
3. In Xcode > Settings > Accounts, sign in with the Apple Account of team
   7FWQ39S7DF. `scripts/release.sh appstore` needs this account to create the
   distribution certificates and profiles.
4. In Certificates, Identifiers & Profiles > Identifiers, register three
   explicit App IDs with no capabilities: `pl.esdesign.brushesquicklook`,
   `pl.esdesign.brushesquicklook.preview` and
   `pl.esdesign.brushesquicklook.thumbnail`. Skip any that Xcode already
   registered.
5. In App Store Connect > Apps, click + > New App. Choose macOS, the name from
   step 15, primary language English, bundle ID `pl.esdesign.brushesquicklook`
   and any SKU, for example `brushesquicklook`.
6. Check that the keychain holds a valid Developer ID Application certificate
   for the team. `security find-identity -v -p codesigning` lists it. Renew it
   in Certificates, Identifiers & Profiles before it expires.
7. At account.apple.com > Sign-In and Security > App-Specific Passwords,
   create a password named `notarytool`. Then store it for notarization:

   ```
   xcrun notarytool store-credentials brushes-quicklook-notary --apple-id <apple-account-email> --team-id 7FWQ39S7DF
   ```

   It prompts for the app-specific password and checks it with Apple. The
   script uses the profile `brushes-quicklook-notary`. Set `NOTARY_PROFILE` to
   use another name.

## Each release

The version is `MARKETING_VERSION` in `project.yml`. The build number is the
commit count of `HEAD`, so every upload needs a new commit.

8. On a clean, committed tree run `scripts/release.sh archive`. It writes
   `build.noindex/release/BrushesQuickLook.xcarchive`. Both artifacts below
   come from this archive. Do not archive again between them.
9. Run `scripts/release.sh appstore`. It exports a signed `.pkg`, checks it and
   uploads it to App Store Connect. `scripts/release.sh appstore --local` stops
   after writing `build.noindex/release/appstore/BrushesQuickLook.pkg`.
10. Wait for the build in App Store Connect > TestFlight, usually 10 to 30
    minutes. Add yourself to an internal testing group with that build.
11. Create a new standard user in System Settings > Users & Groups and log in
    as that user. Install TestFlight from the Mac App Store, sign in and
    install Brushes Quick Look.
12. Open the app once. Turn on both extensions as its setup window describes.
    Copy a few `.abr`, `.brushset` and `.kpp` files into that user's folder.
    In Finder icon view each file shows brush tips. Space bar shows the brush
    grid. File > Open in the app shows the same grid. Log out and delete the
    test user afterwards.
13. Run `scripts/release.sh dmg`. It exports the app with Developer ID,
    notarizes it, staples its ticket and checks it with `syspolicy_check
    distribution`. Then it builds
    `build.noindex/release/BrushesQuickLook-<version>.dmg` from that app, signs
    it, notarizes it, staples the ticket and checks the result with `spctl` and
    `stapler validate`. The last line names the finished DMG.
14. Open the DMG on the test user from step 11, drag the app to Applications
    and repeat step 12. Gatekeeper must open the app without a warning.

## App Store listing

Fill these in the app's page in App Store Connect before the first submission.

15. Name and subtitle, 30 characters each. Keywords, 100 bytes, separated by
    commas. Leave trademarked names such as Photoshop, Procreate and Krita out
    of the name, the subtitle and the keywords. The description may name the
    file formats the app reads, for example "Photoshop brush files (.abr)".
    Never use the word "beta" anywhere in the metadata.
16. Screenshots: 1 to 10 images at 16:10, sized 1280 x 800, 1440 x 900,
    2560 x 1600 or 2880 x 1800, PNG or JPEG without transparency. Show a
    Finder window with thumbnails, the space-bar preview and the app window.
17. Support URL and Privacy Policy URL: the app's page in the tools section of
    the product website. The Support URL must lead to real contact details.
18. App Privacy: choose Data Not Collected. The app makes no network requests
    and stores nothing about the user.
19. Age Rating: answer None or No to every question. Category: Graphics &
    Design, which matches `LSApplicationCategoryType` in the app.
20. Pricing and Availability: price Free, all countries.

## App Review and release

21. Paste these notes into App Review Information > Notes, with the link to a
    small ZIP of sample files that you host on the product website. Use brush
    files you have the right to share:

    ```
    Brushes Quick Look adds Finder thumbnails and the space-bar preview for
    brush files: Photoshop .abr, Procreate .brush and .brushset, and Krita
    .kpp, .myb, .bundle, .gbr and .gih.

    To test:
    1. Open the app once. Its window explains the one setup step.
    2. Turn on both Brushes Quick Look extensions.
       macOS 15 and later: System Settings > General > Login Items &
       Extensions > Quick Look.
       macOS 14: System Settings > Privacy & Security > Extensions > Quick Look.
    3. Download and unzip the sample files: <link>
    4. In Finder icon view the files show brush tips. Select one and press
       Space to see every brush in the file.

    The app also works on its own: File > Open, or drop a brush file on its
    window, shows the same brush grid. No account or network access is needed.
    ```

22. Under App Store Version Release choose "Manually release this version".
    Select the tested build, click Add for Review, then Submit for Review.
23. After approval the status is Pending Developer Release. Upload the DMG from
    step 13 to the product website, then click Release This Version in App
    Store Connect. The App Store can take up to 24 hours to show it.
