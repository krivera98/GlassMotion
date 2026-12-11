# Renders

The paper, tape, pin, film, camera and cork images in `Shared/Renders` are rendered with
Blender's Python module (`bpy`, Blender 5.0, which needs Python 3.11):

    uv venv -p 3.11 venv && VIRTUAL_ENV=$PWD/venv uv pip install bpy numpy pillow
    mkdir -p out
    venv/bin/python job_passes.py   # pass-movie, pass-library, pass-flight, in all three sizes
    venv/bin/python job_cards.py    # polaroid-1/2, print-land/port, old-land/port
    venv/bin/python job_sprites.py  # tape-1/2, pin, film-2/3
    venv/bin/python job_camera.py   # camera-wide, camera-square
    venv/bin/python job_cork.py     # cork.jpg

then copy `out/*` to `Shared/Renders`. Sheets of paper render as one overlay each: the
shadow on the table around the sheet, and over the sheet black where it is in shade and
white where it shines, so the app can lay it over paper of any color with its text and
pictures already on it. Sizes and positions in the scripts match the layouts in
`PassCards.swift` and `PhotoFrames.swift`.
