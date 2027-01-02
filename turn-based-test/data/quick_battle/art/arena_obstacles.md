# Arena obstacle atlas

The [atlas](arena_obstacles.png) was made with the built-in image generation tool. [ArenaObstacles](../../../Scripts/arena_obstacles.gd) uses four columns and three rows, indexed from zero. The marketplace, basement and training yard keep their existing crate, barrel and training dummy as breakable props.

| Venue | Permanent frame | Breakable frame or sprite |
|---|---:|---|
| Marketplace | 0 | orange_crate.png |
| Taverna Basement | 1 | wine_barrel.png |
| Favela Ludus | 2 | training_post.png |
| Underground Pit | 3 | 8 |
| Capua | 4 | 9 |
| Coastal Arena | 5 | 10 |
| Garrison | 6 | 11 |

## Generation prompt

Create a single transparent PNG game tileset atlas, landscape 4:3 aspect ratio, strictly aligned FOUR COLUMNS x THREE ROWS grid of 12 separate square cells, each with ONE different isolated ancient Roman gladiator arena obstacle. Cell borders are INVISIBLE. No captions no text no UI. Genuine transparent alpha all around each item. Retro hand-pixelled 16-bit pixel art, each item should look like 32x32 pixels enlarged in crisp hard squares, bold 1-pixel near-black outside outlines, clearly lit from upper left, strong clusters of shadow, bold highlights, readable at tiny size. Orthographic front facing with top visible from 30 degrees above, verticals straight, bases horizontal, no isometric rotation. Center each object inside its own equal-size square cell, same baseline, ~78% cell height and width, each object is a chunky freestanding knee-to-waist height object taking one square tile, no pedestals separate from the object, no scene, no ground, no loose elements or particles, only a very small soft contact shadow under each prop. Leave clear transparent padding on ALL four sides of EVERY item. Make two rows of cold stone or metal columns and a third row of warm wooden destructible objects.
TOP row left to right: 1. stout cool grey square marble market weighing pedestal with bronze scales relief on its front; 2. stout dark blue-grey masonry cellar pillar with an iron ring on front; 3. ivory stone square training yard monument with a red shield relief on front; 4. dark basalt octagonal underground arena pillar bound with steel bands and rivets.
MIDDLE row left to right: 1. ornate white fluted round marble column stump with gold laurel trim; 2. blue-grey stone mooring bollard with heavy iron chain wrapped around; 3. squat gunmetal fortified square Roman military post with gold eagle emblem and red inset; 4. simple short round grey granite column.
BOTTOM row left to right: 1. breakable honey wood cage made of wooden slats bound with tan rope; 2. breakable large orange terracotta amphora with handles with bold black geometric stripe; 3. breakable rustic orange wooden cargo crate with diagonal wooden cross planks and rope; 4. breakable rough wooden spiked barricade with red painted wood and gold rope. No overlap, each prop equally spaced. Center coordinates in fractions of the entire canvas x=.125, .375, .625, .875 and y=.167, .5, .833.
