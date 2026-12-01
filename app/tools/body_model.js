// Converts the body outlines of react-native-body-highlighter (MIT, ELABBASSI Hicham) into the JSON the app draws.
// Paths are normalised to absolute lines and curves (svgpath, MIT) so Android's path parser reads them.
// Usage: node app/tools/body_model.js <package dir> <svgpath dir> <out dir>
const fs = require('fs'), [pkg, svgpathDir, out] = process.argv.slice(2);
const svgpath = require(svgpathDir);
const plain = d => d && svgpath(d).abs().unarc().unshort().round(2).toString();
const wrap = s => fs.readFileSync(`${pkg}/dist/components/Svg${s}Wrapper.js`, 'utf8');
const outline = (src, side) => (src.match(new RegExp(`side === "${side}" && \\(<react_native_svg_1.Path[^>]*?d="([^"]+)"`)) || [])[1];
for (const [sex, file, Wrap] of [['male', 'body', 'Male'], ['female', 'bodyFemale', 'Female']])
  for (const side of ['front', 'back']) {
    const name = file + side[0].toUpperCase() + side.slice(1);
    const parts = require(`${pkg}/dist/assets/${name}.js`)[name];
    const vb = (wrap(Wrap).match(new RegExp(`side === "front" \\? "([^"]+)" : "([^"]+)"`)) || []).slice(1);
    fs.writeFileSync(`${out}/${sex}-${side}.json`, JSON.stringify({
      viewBox: (side === 'front' ? vb[0] : vb[1]).split(' ').map(Number), outline: plain(outline(wrap(Wrap), side)) || null,
      parts: parts.map(p => ({slug: p.slug, paths: [...(p.path.left || []), ...(p.path.right || []), ...(p.path.common || [])].map(plain)}))}));
  }
