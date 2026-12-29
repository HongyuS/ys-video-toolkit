# Celestia 应用图标

`ys-video-player/Resources/Celestia.icon` 是 Icon Composer 格式的 Liquid Glass 图标。其中 `Assets/` 下的 SVG 图层全部由本目录的脚本生成；`icon.json`（分组、玻璃效果、阴影、深色/着色模式下的参数）是手工维护的。

画面取自游戏内的仰视视角：在塔楼所在的圆形大厅里抬头看塔，塔顶悬着徽饰，光从正上方的天窗照下来，四周墙上的壁龛亮着灯，越往高处灯越暗、越稀疏。

## 目录

| 文件 | 作用 |
|---|---|
| `generate_icon.py` | 生成 5 个 SVG 图层（只依赖 numpy） |
| `preview.sh` | 重新生成图层，并用 Icon Composer 自带的 `ictool` 渲染预览图（默认写到系统临时目录下的 `celestia-icon-preview/`，可用环境变量 `CELESTIA_PREVIEW_DIR` 指定，不写进仓库） |
| `fit_camera.py` | 从参考截图上量到的像素数据反推相机参数，以及塔各层的高度和半径 |
| `measure_crest.py` | 徽饰测量辅助：从参考截图抠出徽饰，输出带网格的放大图，便于逐点读坐标（需要 OpenCV） |

## 用法

需要 [uv](https://docs.astral.sh/uv/)，以及 Xcode 26 或更高版本（自带 Icon Composer 和 `ictool`）。

```bash
cd ys-video-player/scripts/icon

# 重新生成图层并渲染 Default / Dark / TintedLight / ClearLight 四种外观
./preview.sh
# 只渲染指定外观
./preview.sh Default Dark

# 只生成 SVG（默认写入 ../../Resources/Celestia.icon/Assets）
uv run generate_icon.py
uv run generate_icon.py --out /path/to/dir

# 相机与塔身尺寸的拟合
uv run fit_camera.py

# 徽饰测量辅助（参考截图不在仓库中，需自行提供，2000×1125，塔轴约在 x=1000）
uv run --group measure measure_crest.py --ref /path/to/screenshot.jpg
```

生成结果是确定的：同一份脚本重复运行，输出的 SVG 逐字节相同。

## 图层

`icon.json` 中的分组，从前到后：

| 分组 | 图层 | 玻璃效果 | 内容 |
|---|---|---|---|
| Sparkles | `sparkles.svg` | 关 | 漂浮的光尘，以及照在塔顶周围的一层淡淡的光 |
| Tower | `central_tower.svg` | 开（高光 + 阴影） | 塔楼 |
| Crest | `celestial_crest.svg` | 开（高光 + 阴影 + 轻微半透明） | 徽饰 |
| Hall | `skylight_oculus.svg`、`rotunda_galleries.svg` | 关 | 顶部射入的光与落向塔顶的光柱；暗色墙面、层檐线、壁龛灯 |

背景渐变写在 `icon.json` 的 `fill-specializations` 里，浅色与深色外观各一套；着色（Tinted）外观下大厅两层会降低不透明度，让塔和徽饰更突出。

## 几何从哪来

所有立体元素都用**同一台针孔相机**投影，所以透视彼此一致，并且与参考截图的视角相同。

- **相机**：参考截图以塔轴为中心裁成正方形。大厅立柱向上汇聚，消失点在画面中心上方约 875 px；按游戏约 45° 的垂直视角，算出仰角约 41.7°。塔轴放在镜头前 10 个单位处，以此确定比例。
- **塔**：一摞同轴的圆台和圆盘。每一层的高度和半径，都由截图中该层轮廓的最高点和半宽反解得到（`fit_camera.py`）。每层的侧面取上下两个圆投影后的外包轮廓；仰视能看到的底面单独着色；按从上到下的顺序叠画，下层遮挡上层。中层柱廊是半径 1.05 的一圈 8 根柱子，其中一根正对镜头，所以能看到 5 根；柱子的水平位置和柱顶高度都与截图吻合（中间、内侧、外侧三档柱子相对塔轴的水平偏移分别为 0 / 84 / 115 px）。
- **顶光**：天窗在塔的正上方、画面之外，只画它投下的光。顶部的光由 160 层很淡的半透明区域叠成，每一层的边界都是一圈墙面圆环的投影，和背景里的层檐弧线同属一组透视曲线，所以光的明暗过渡顺着大厅的透视：越高越亮，沿墙面向下逐渐变暗，最底部渐入、没有接缝。另有一道落向徽饰和塔顶的光柱，以及塔顶周围一层淡淡的照亮（这一层放在最前面的光尘图层里，塔本身的图层不受影响）。
- **墙面与灯**：墙是圆柱形内壁，一直向上延伸出画面（12 层）。灯按壁龛网格排布：每层两排，两排上下对齐，相邻两层错开半格。下层约 68% 的灯亮着，越往上点亮的比例越低、亮度越暗（`lamp_density` / `lamp_brightness`）；灯的位置投影到画面上，越远越小，再叠加随机的大小和亮度。随机数种子固定。
- **徽饰**：截图里徽饰的圆环几乎是正圆，说明它正对镜头，因此直接在画面上量取轮廓。剑、双角（含内侧尖刺和倒钩）、两翼的关键点，是在 `measure_crest.py` 输出的网格图上逐点读出的；圆环是按截图拟合的椭圆（竖直半径约为水平的 0.87）。坐标原点为截图像素 (640, 100)，换算到图标画布的公式见 `generate_icon.py` 中的 `c2i()`。截图里徽饰比塔轴偏右约 4 px，这里对齐到了塔轴。

## 修改指引

| 想改什么 | 在 `generate_icon.py` 里找 |
|---|---|
| 视角 | `CAM`、`PITCH`、`FOCAL`（改了视角，塔的尺寸要用 `fit_camera.py` 重新拟合） |
| 塔的分层 | `tower()` 中的 `frustum(...)` 调用；柱廊在 `COL_RING` / `COL_R`；配色在 `STONE` / `GOLD` / `RECESS` |
| 徽饰轮廓 | `RING`、`HORN_INNER`、`BLADE_R`、`WING_L`，以及 `crest()` 里的明暗面 |
| 顶光 | `LIGHT_Z`（光从哪个高度开始渐入、到哪个高度最亮）、`LIGHT_PEAK`（顶部最大不透明度）、`oculus()` 里的权重曲线；`beam` 是光柱；塔顶周围的照亮在 `sparkles()` 的 `spill` |
| 灯 | `TIERS`（层檐高度）、`lamp_density` / `lamp_brightness`（随高度变化的点亮比例与亮度）；`galleries()` 里的 `n_col`（每圈灯位数）和随机范围 |
| 光尘 | `sparkles()` |

改完运行 `./preview.sh` 查看效果；分组和玻璃效果参数在 `Celestia.icon/icon.json` 中调整，也可以直接用 Icon Composer 打开 `Celestia.icon` 编辑。

## 已知局限

- 参考截图不放进仓库，所以 `measure_crest.py` 需要自行提供截图；`generate_icon.py` 和 `fit_camera.py` 不依赖截图。
- 45° 垂直视角是按游戏默认值假设的，不是测量值。把塔的投影叠回截图，轮廓基本重合，可以侧面说明这个假设大致成立。
- 相比原画面做了简化：螺旋坡道简化为一圈水平金环；塔身饰板、塔底拱门、大厅立柱和壁龛造型都省略了；光尘是在画面上随机分布的，没有做透视。
