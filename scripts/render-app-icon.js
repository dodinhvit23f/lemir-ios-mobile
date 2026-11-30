// Renders the 1024 px app icon from the web client's flower logo.
//
//   npm install --prefix /tmp/iconkit sharp
//   node scripts/render-app-icon.js <path-to-florist-fe> /tmp/iconkit
const path = require("path");

const web = path.resolve(process.argv[2] || "../Bloemist/florist-fe");
const modules = path.resolve(process.argv[3] || web);
const sharp = require(require.resolve("sharp", {paths: [modules]}));

const background = "#FAF7F4";
const size = 1024;
const flower = 760;
const output = path.join(__dirname, "../Lemir/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png");

(async () => {
    const logo = await sharp(path.join(web, "public/flower.svg"), {density: 300})
        .resize(flower, flower, {fit: "contain", background: {r: 0, g: 0, b: 0, alpha: 0}})
        .png()
        .toBuffer();
    await sharp({create: {width: size, height: size, channels: 4, background}})
        .composite([{input: logo, gravity: "centre"}])
        // The App Store rejects icons with an alpha channel.
        .flatten({background})
        .removeAlpha()
        .png()
        .toFile(output);
    console.log(output);
})();
