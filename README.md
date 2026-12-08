# PS Surface Roughness

[한국어](#ps-surface-roughness) | [English](#ps-surface-roughness-english)

[![Conference](https://img.shields.io/badge/OPC%202026-Poster-1f3a93)](docs/OPC2026_poster.pdf)
[![MATLAB](https://img.shields.io/badge/MATLAB-Image%20Processing%20Toolbox-e16737)](#빠른-시작)
[![Method](https://img.shields.io/badge/Method-Photometric%20Stereo-2f6fd0)](#원리)

**포토메트릭 스테레오 기반 표면 거칠기 추출 방법**
Surface Roughness Extraction Method based on Photometric Stereo

> **오지현**, 황희찬, 박유본, 조한진\*
> 홍익대학교 전자전기융합공학과 · Visual Intelligence Laboratory
> **Optics and Photonics Congress 2026 (OPC 2026)** · 2026년 7월 21일 · 포스터 발표

8방향 LED로 촬영한 영상에서 포토메트릭 스테레오(PS)로 표면 법선(Surface Normal)을 복원하고, 법선의 **Nx 성분 프로파일에 산술평균 거칠기(Ra)를 적용**해 표면 거칠기를 **비접촉식으로 정량화**하는 MATLAB 구현입니다.
OPC 2026에 발표한 논문의 실험 코드, 데이터셋, 결과 그림을 모두 담고 있어 논문의 결과를 그대로 재현할 수 있습니다.

![논문 결과 그림](docs/images/paper_figure.png)
<sub>그림 1. 거칠기 수준이 다른 세 시편의 결과. 열: 실제 물체, 입력 영상(빨간 선 = 분석 행, 노란 구간 = 중앙 20%), Albedo 프로파일, Nx 프로파일</sub>

---

## 핵심 요약

- 접촉식 조도계 없이 **카메라 1대 + LED 8개**만으로 표면 거칠기를 수치화합니다.
- 크롬볼 반사 하이라이트로 **광원 방향을 직접 캘리브레이션**하고, **유사역행렬(pinv) 기반 최소제곱**으로 모든 픽셀의 법선을 한 번의 행렬곱으로 계산합니다.
- 구 가장자리의 법선 왜곡을 피하려고 유효 구간의 **중앙 20%만** 분석합니다.
- 거칠기가 커질수록 Ra가 단조 증가했습니다: **0.0208 → 0.0613 → 0.2572** (Level 1 대비 3.0배, 12.4배).

## 연구 배경

표면 거칠기는 부품의 마찰, 마모, 도장 품질, 결함 여부를 결정하는 중요한 지표입니다. 일반적인 측정은 탐침이 표면을 긁고 지나가는 **접촉식 조도계**를 쓰는데, 측정이 느리고 표면을 손상시킬 수 있으며 한 번에 한 선만 측정합니다.

포토메트릭 스테레오는 조명 방향만 바꿔 찍은 여러 장의 2D 영상으로 픽셀마다 표면의 기울기(법선)를 복원합니다. 표면이 거칠수록 법선이 픽셀마다 더 크게 흔들리므로, **법선의 변동을 거칠기 지표로 바꿀 수 있다**는 것이 이 연구의 아이디어입니다.

## 원리

### 1. 포토메트릭 스테레오 (Lambertian 모델)

픽셀의 밝기 $I_k$는 반사율 $\rho$, 단위 법선 $\mathbf{n}$, $k$번째 광원 방향 $\mathbf{l}_k$로 표현됩니다.

$$I_k = \rho\,(\mathbf{n}\cdot\mathbf{l}_k), \qquad \mathbf{I} = \mathbf{L}\,\mathbf{g}, \quad \mathbf{g} = \rho\,\mathbf{n}$$

LED가 8개($N=8 > 3$)이므로 과결정(overdetermined) 시스템이 되고, 최소제곱 해는 다음과 같습니다.

$$\mathbf{G} = \mathbf{L}^{+}\,\mathbf{I}, \qquad \rho = \lVert\mathbf{g}\rVert, \qquad \mathbf{n} = \mathbf{g}/\lVert\mathbf{g}\rVert$$

### 2. 크롬볼 광원 캘리브레이션

거울 구(크롬볼)에 생기는 하이라이트 위치 $(p_x, p_y)$와 구 중심 $(x_c, y_c)$, 반지름 $r$로 그 지점의 구면 법선을 구하고, 반사 법칙으로 광원 방향을 역산합니다. ($\mathbf{v} = [0,0,1]$은 카메라 시선 방향)

$$\mathbf{n} = \frac{1}{r}\Big[p_x-x_c,\; -(p_y-y_c),\; \sqrt{r^2-(p_x-x_c)^2-(p_y-y_c)^2}\Big], \qquad \mathbf{l} = 2(\mathbf{n}\cdot\mathbf{v})\,\mathbf{n}-\mathbf{v}$$

### 3. Nx 프로파일 기반 Ra

Ra는 평균선 기준 높이 편차의 절댓값 평균입니다. 본 연구는 높이 $y(x)$ 대신 **좌우 기울기를 나타내는 법선의 Nx 성분**을 사용합니다.

$$Ra = \frac{1}{L}\int_0^L |y(x)|\,dx \;\;\Rightarrow\;\; Ra_{N_x} = \frac{1}{L}\sum_{i=1}^{L}\big|N_x(i)-\overline{N_x}\big|, \quad L = 100\ \text{px}$$

<p align="center"><img src="docs/images/led_directions.png" width="430" alt="캘리브레이션된 LED 방향"></p>
<p align="center"><sub>그림 2. 크롬볼로 캘리브레이션한 8개 LED 방향. 방위각 약 45° 간격, 천정각 33°~42°</sub></p>

## 처리 흐름

![표면 거칠기 추정 파이프라인](docs/images/ra_pipeline.png)
<sub>포스터의 파이프라인 요약: 입력 영상 → PS 처리 → 법선 성분 분해 → Nx 선택 → Ra 계산</sub>

코드 단위로 보면 다음과 같습니다.

```mermaid
flowchart LR
    A["크롬볼 영상 8장"] --> B["CalibrateLight<br/>하이라이트 검출 → 광원 방향 L"]
    C["물체 마스크"] --> D["AutoCropFromMask<br/>Otsu + 연결 성분 점수"]
    D --> E["분석 행 선택<br/>+ 중앙 20% 크롭"]
    F["물체 영상 8장"] --> G["전처리<br/>포화/그림자 클리핑<br/>LED 밝기 정규화"]
    E --> G
    B --> H["NormalMap<br/>G = pinv(L)·I"]
    G --> H
    H --> I["Nx 프로파일"]
    I --> J["Ra 계산<br/>(중앙 100 px)"]
    J --> K["Fig 1~9 · Ra_result.txt<br/>논문 Figure · CSV"]
```

## 구현 상세

| 단계 | 파일 | 구현 내용 |
|---|---|---|
| 1. 광원 캘리브레이션 | `CalibrateLight.m` | 크롬볼 마스크의 중앙 70% ROI에서 가장 큰 영역으로 구 중심·반지름 추정 → 반지름 0.75 이내만 사용(가장자리 반사 왜곡 배제) → 가우시안 블러(σ=2) 후 최댓값 95% 이상을 하이라이트로 검출, 모폴로지 정리(`bwareaopen`, `imclose`) → **밝기 가중 무게중심**으로 서브픽셀 위치 계산 → 반사 법칙으로 L 역산. 하이라이트 평균 밝기를 신뢰도 점수로 삼아 상위 N개 LED 선택 |
| 2. 마스크 자동 처리 | `AutoCropFromMask.m` | **Otsu 자동 임계값**으로 이진화하고 밝은 쪽/어두운 쪽 두 극성을 모두 시도. 연결 성분마다 `30·테두리접촉 + 20·중심거리 + 3·\|log(가로/세로)\| + 과대면적 패널티 − 10·(중심 포함)` 점수를 매겨 물체를 선택. 마스크 종류가 바뀌어도 임계값을 손으로 바꿀 필요가 없음 |
| 3. 분석 구간 결정 | `Stereo.m` | 마스크 픽셀이 가장 많은 행을 자동 선택(또는 직접 지정) → 유효 구간 중 **중앙 `centerCropRatio`(20%)** 만 남겨 곡면 가장자리의 법선 왜곡 제거 |
| 4. 입력 전처리 | `Stereo.m` | 분석 행만 읽어 메모리 절약 → 포화(>0.95)·그림자(<0.05) 클리핑 → **LED 밝기 정규화**: LED마다 마스크 내부 95번째 백분위 밝기를 구해 중앙값에 맞추는 gain 보정(법선이 한쪽으로 기우는 현상 완화) → 평균 밝기 0.02 미만 픽셀 제거 |
| 5. 법선 계산 | `NormalMap.m` | 유효 픽셀 전체를 `[N × 픽셀수]` 행렬로 묶어 **`pinv(L)`을 한 번만 계산**하고 행렬곱 한 번으로 전 픽셀의 법선·반사율 동시 계산. 픽셀 루프 + `inv(L'L)` 방식보다 빠르고, SVD 기반이라 조명 방향이 치우쳐도 수치적으로 안정 |
| 6. 거칠기 지표 | `Stereo.m` | 논문 지표(Ra_dev_Nx) 외에 비교용 지표 4그룹 계산: **A** 인접 픽셀 차분(고주파), **B** 평균 법선 대비 편차(저주파, 논문 지표), **C** Nz>0.8 신뢰 구간, **D** FFT 저역/고역 분리 |
| 7. 결과 저장 | `Stereo.m`, `GeneratePaperFigure.m` | 실행마다 `results/<타임스탬프>_<물체>_row<행>_crop<비율>/`에 그림 9장과 `Ra_result.txt` 저장. 논문 그림은 시편마다 **물체 중심을 0으로 맞춘 상대 X축**으로 정렬해 4열 표 형식으로 생성하고 `paper_metrics.csv` 저장 |

## 실험 환경

| 항목 | 내용 |
|---|---|
| 측정 장비 | Surf.Finder-SF (돔 하우징 + 다방향 조명 + 상단 카메라·렌즈) |
| 조명 | 백색 LED 8개, 방위각 약 45° 간격, 천정각 33°~42° (캘리브레이션 결과, [`calibratedLight.txt`](calibratedLight.txt)) |
| 영상 | 2048 × 2048, 8-bit 흑백 BMP, LED 1개씩 점등해 8장 촬영 |
| 캘리브레이션 도구 | 크롬볼 (`DataSet/chrome/`) |
| 시편 | Level 1 육각 기둥(광택, 매끈함) · Level 2 원기둥(무광) · Level 3 원기둥(윗면 스크래치) |
| 분석 조건 | 시편당 1개 행, 유효 구간 중앙 20%, Ra 평가 길이 L = 100 px |

| 측정 장비 (Surf.Finder-SF) | 법선 성분 Nx · Ny · Nz | 입력 영상과 분석 구간 (Level 3) |
|---|---|---|
| <img src="docs/images/hardware.png" width="260" alt="측정 장비"> | <img src="docs/images/nx_concept.png" width="260" alt="Nx Ny Nz 개념도"> | <img src="docs/images/input_row_scratched.png" width="260" alt="입력 영상과 분석 행"> |
| 돔 하우징 안에 다방향 LED, 위에 카메라·렌즈 | Nx = 좌우 기울기, Ny = 상하 기울기, Nz = 카메라 방향 | 빨간 선 = 분석 행, 노란 구간 = 중앙 20% |

## 결과

거칠기가 커질수록 Nx 프로파일의 변동과 Ra가 함께 증가했습니다.

| 거칠기 수준 | 시편 | 분석 행 | Albedo 평균 (표준편차) | **Ra (Nx 편차, 논문 지표)** | Level 1 대비 |
|---|---|---|---|---|---|
| Level 1 | 육각 기둥 (`hexagonalP`) | 945 | 0.951 (0.019) | **0.0208** | 1.0× |
| Level 2 | 원기둥 (`circle`) | 920 | 0.852 (0.053) | **0.0613** | 3.0× |
| Level 3 | 스크래치 원기둥 (`scratched_circle`) | 966 | 0.739 (0.170) | **0.2572** | 12.4× |

전체 수치는 [`results/20260520_113444_paperFig_crop20/paper_metrics.csv`](results/20260520_113444_paperFig_crop20/paper_metrics.csv)에 있습니다.

![Ra 비교](docs/images/ra_comparison.png)

### 지표 선택에 대한 분석

인접 픽셀 간 차이(|ΔNx|)의 평균은 **미세한 고주파 질감**만 반영합니다. 이 지표로는 스크래치 시편(0.0472)이 무광 원기둥(0.0542)보다 오히려 낮게 나와 순서가 뒤집힙니다. 스크래치는 폭이 수십 픽셀에 걸친 **완만하고 큰 기울기 변화**라 인접 픽셀 차이로는 잡히지 않기 때문입니다.

반면 **평균 법선 대비 편차(Ra 정의 그대로)** 는 저주파의 큰 굴곡까지 누적하므로 세 시편의 순서를 정확히 구분하고, 스크래치 시편을 12.4배로 크게 분리합니다. 그래서 논문 지표로 편차 기반 Ra를 사용했습니다.

| Nx 편차 프로파일 (Level 3) | Surface Normal 프로파일 (Level 2) |
|---|---|
| ![편차 프로파일](docs/images/deviation_profile_scratched.png) | ![법선 프로파일](docs/images/normal_profile_circle.png) |

## 포스터

<p align="center"><a href="docs/OPC2026_poster.pdf"><img src="docs/images/poster.png" width="640" alt="OPC 2026 포스터"></a></p>
<p align="center"><sub>OPC 2026 발표 포스터 (클릭하면 PDF)</sub></p>

## 빠른 시작

**요구 사항**: MATLAB (R2020b 이상 권장), Image Processing Toolbox
(`graythresh`, `bwareaopen`, `regionprops`, `imgaussfilt`, `imfill`, `bwconncomp` 사용)

저장소 루트를 MATLAB 현재 폴더로 지정한 뒤 실행합니다.

```matlab
% 단일 시편: 8개 LED 모두 사용, 분석 행 자동 선택, 중앙 20%만 분석
raResult = Stereo('DataSet', 'scratched_circle', 8, 8, 0, 0.2);

% 분석 행 직접 지정
raResult = Stereo('DataSet', 'circle', 8, 8, 920, 0.2);

% 논문 Figure 1 재현 (3개 시편, 4열 표 형식 + CSV)
GeneratePaperFigure('DataSet', {'hexagonalP','circle','scratched_circle'}, {'1','2','3'}, 0, 0.2);

% 복수 시편 비교 그림 + CSV
RunComparison('DataSet', {'circle','scratched_circle'}, {'normal','scratch'}, 0, 0.2);
```

| 함수 | 인자 |
|---|---|
| `Stereo(directory, objectName, numLights, numBest, targetRow, centerCropRatio)` | `targetRow = 0`이면 자동 선택, `centerCropRatio`는 0~1 (1 = 전체) |
| `CalibrateLight(chromeDir, numLights, numBest)` | 신뢰도 상위 `numBest`개 LED 선택, `calibratedLight.txt` 저장 |

### 데이터 형식

```
DataSet/
├── chrome/            chrome.0.bmp ~ chrome.7.bmp, chrome.mask.bmp
└── <objectName>/      <objectName>.0.bmp ~ .7.bmp, <objectName>.mask.bmp
```

파일 번호 `k`는 `k+1`번째 LED만 켜고 찍은 영상입니다. 새 시편은 같은 규칙으로 폴더를 추가하면 됩니다.

### 출력

| 파일 | 내용 |
|---|---|
| `fig1_input_row.png` | 입력 영상 + 분석 행 + 크롭 구간 |
| `fig2_normal_profile.png` | Nx, Ny, Nz 프로파일 |
| `fig3_tilt_angle.png` | 기울기 각도 θ = arccos(Nz) |
| `fig4_albedo_profile.png` | 반사율 프로파일 |
| `fig5_dNx_roughness.png` | 인접 픽셀 Nx 변화량 |
| `fig6_Ra_summary.png` | 전체 지표 요약 |
| `fig7_fft_separation.png` | FFT 저역/고역 분리 |
| `fig8_deviation_profile.png` | Nx·Albedo 편차 프로파일 |
| `fig9_nz_trust_region.png` | Nz > 0.8 신뢰 구간 |
| `Ra_result.txt` | 모든 Ra 지표 수치 |

## 파일 구성

| 경로 | 역할 |
|---|---|
| `Stereo.m` | 메인 파이프라인 (마스크 → 전처리 → 법선 → Ra → 시각화·저장) |
| `CalibrateLight.m` | 크롬볼 하이라이트 기반 광원 방향 캘리브레이션 |
| `NormalMap.m` | pinv 행렬 연산 기반 법선·반사율 계산 |
| `AutoCropFromMask.m` | Otsu + 연결 성분 점수 기반 물체 마스크 자동 검출 |
| `GeneratePaperFigure.m` | 논문용 4열 Figure와 `paper_metrics.csv` 생성 |
| `RunComparison.m` | 복수 시편 비교 그림(Fig 20~24)과 CSV |
| `RunComparison_CommonXLim.m` | 비교 그림, 공통 절대 X축 버전 |
| `RunComparison_RelativeX.m` | 비교 그림, 물체 중심 기준 상대 X축 버전 |
| `calibratedLight*.txt` | 캘리브레이션된 광원 방향 (선택 LED / 전체 + 점수) |
| `DataSet/` | 크롬볼과 시편 4종 원본 영상(BMP)과 마스크 |
| `results/` | 논문에 사용한 실행 결과 |
| `docs/` | 포스터 PDF와 README 그림 |

## 한계 및 향후 과제

- Ra 값은 법선 성분(무차원) 단위라 접촉식 조도계의 µm 단위 Ra와 직접 비교할 수 없습니다. 기준 시편으로 µm 환산 관계를 구하는 것이 다음 과제입니다.
- 시편당 1개 행, Nx 성분만 사용했습니다. 여러 행 평균이나 Ny를 함께 쓰는 2D 영역 거칠기(Sa)로 확장할 수 있습니다.
- 원거리 광원·정사영 카메라·Lambertian 반사를 가정합니다. Level 1처럼 광택이 있는 시편은 정반사 하이라이트가 법선을 왜곡할 수 있습니다.
- 시편 수가 3개로 적어 통계적 검증이 더 필요합니다.
- `Stereo.m`의 Group D(FFT) 계산은 행 벡터와 열 벡터 필터의 곱이 행렬로 확장되는 문제가 있어, 해당 수치와 `fig7`은 참고용입니다. 논문 지표(Group B)에는 영향이 없습니다.

## 참고 문헌

1. R. J. Woodham, "Photometric method for determining surface orientation from multiple images," *Optical Engineering*, 19(1), 139–144, 1980.
2. K. Sushil, J. Ramkumar, and C. Chandraprakash, "Surface roughness analysis: A comprehensive review of measurement techniques, methodologies, and modeling," *Journal of Micromanufacturing*, 9(1), 107–130, 2026.

## 인용

```bibtex
@inproceedings{oh2026psroughness,
  title     = {Surface Roughness Extraction Method based on Photometric Stereo},
  author    = {Oh, Jihyeon and Hwang, Heechan and Bak, Yubon and Cho, Hanjin},
  booktitle = {Optics and Photonics Congress (OPC)},
  year      = {2026}
}
```

## 사사

본 논문은 2026년 교육부 및 세종시의 재원으로 세종RISE센터의 지원을 받아 수행된 지역혁신중심 대학지원체계(RISE)의 결과입니다. (2026-RISE-08-002)

## 만든 사람

- **오지현** (제1저자) · 홍익대학교 전자전기융합공학과, Visual Intelligence Laboratory
- 공동 저자: 황희찬, 박유본, 조한진(교신저자)


---
---

# PS Surface Roughness (English)

**Surface Roughness Extraction Method based on Photometric Stereo**

> **Jihyeon Oh**, Heechan Hwang, Yubon Bak, and Hanjin Cho\*
> Department of Electronic and Electrical Convergence Engineering, Hongik University · Visual Intelligence Laboratory
> **Optics and Photonics Congress 2026 (OPC 2026)** · July 21, 2026 · Poster presentation

A MATLAB implementation that reconstructs surface normals with photometric stereo (PS) from images taken under 8 LED directions, then applies the **arithmetic mean roughness (Ra) to the Nx profile of the normals** to quantify surface roughness **without contact**.
This repository contains the code, dataset, and result figures of the OPC 2026 paper, so the paper's results can be reproduced as they are.

## Highlights

- Quantifies surface roughness with **one camera and 8 LEDs**, no contact profilometer.
- **Calibrates light directions directly** from chrome-ball specular highlights, and solves the normals of all pixels in a single matrix product using **pseudo-inverse (pinv) least squares**.
- Analyzes only the **central 20%** of the valid region to avoid normal distortion near curved edges.
- Ra increased monotonically with roughness: **0.0208 → 0.0613 → 0.2572** (3.0× and 12.4× of Level 1).

## Motivation

Surface roughness determines friction, wear, coating quality, and defects of a part. It is usually measured with a **contact profilometer** whose stylus drags across the surface: it is slow, can damage the surface, and measures one line at a time.

Photometric stereo recovers the surface orientation (normal) of every pixel from several 2D images taken under different light directions. A rougher surface makes the normal fluctuate more from pixel to pixel, so **the variation of the normal can be turned into a roughness measure**. That is the idea of this work.

## Principle

### 1. Photometric stereo (Lambertian model)

The intensity $I_k$ of a pixel is given by its albedo $\rho$, unit normal $\mathbf{n}$, and the $k$-th light direction $\mathbf{l}_k$.

$$I_k = \rho\,(\mathbf{n}\cdot\mathbf{l}_k), \qquad \mathbf{I} = \mathbf{L}\,\mathbf{g}, \quad \mathbf{g} = \rho\,\mathbf{n}$$

With 8 LEDs ($N = 8 > 3$) the system is overdetermined, and the least-squares solution is

$$\mathbf{G} = \mathbf{L}^{+}\,\mathbf{I}, \qquad \rho = \lVert\mathbf{g}\rVert, \qquad \mathbf{n} = \mathbf{g}/\lVert\mathbf{g}\rVert$$

### 2. Chrome-ball light calibration

From the highlight position $(p_x, p_y)$ on a mirror sphere with center $(x_c, y_c)$ and radius $r$, the sphere normal at that point is computed, and the light direction follows from the law of reflection ($\mathbf{v} = [0,0,1]$ is the viewing direction).

$$\mathbf{n} = \frac{1}{r}\Big[p_x-x_c,\; -(p_y-y_c),\; \sqrt{r^2-(p_x-x_c)^2-(p_y-y_c)^2}\Big], \qquad \mathbf{l} = 2(\mathbf{n}\cdot\mathbf{v})\,\mathbf{n}-\mathbf{v}$$

### 3. Ra on the Nx profile

Ra is the mean absolute deviation of the height from its mean line. Instead of the height $y(x)$, this work uses the **Nx component of the normal, which represents the left-right slope**.

$$Ra = \frac{1}{L}\int_0^L |y(x)|\,dx \;\;\Rightarrow\;\; Ra_{N_x} = \frac{1}{L}\sum_{i=1}^{L}\big|N_x(i)-\overline{N_x}\big|, \quad L = 100\ \text{px}$$

## Pipeline

```mermaid
flowchart LR
    A["8 chrome-ball images"] --> B["CalibrateLight<br/>highlight detection → light dirs L"]
    C["Object mask"] --> D["AutoCropFromMask<br/>Otsu + component scoring"]
    D --> E["Row selection<br/>+ central 20% crop"]
    F["8 object images"] --> G["Preprocessing<br/>saturation/shadow clipping<br/>LED intensity normalization"]
    E --> G
    B --> H["NormalMap<br/>G = pinv(L)·I"]
    G --> H
    H --> I["Nx profile"]
    I --> J["Ra<br/>(central 100 px)"]
    J --> K["Fig 1–9 · Ra_result.txt<br/>paper figure · CSV"]
```

## Implementation details

| Stage | File | What it does |
|---|---|---|
| 1. Light calibration | `CalibrateLight.m` | Estimates the sphere center and radius from the largest region in the central 70% ROI of the chrome-ball mask → uses only the inner 0.75 radius (rejects distorted rim reflections) → after a Gaussian blur (σ = 2), takes pixels ≥ 95% of the maximum as the highlight and cleans it with morphology (`bwareaopen`, `imclose`) → **intensity-weighted centroid** for sub-pixel position → light direction by the law of reflection. The mean highlight intensity is used as a confidence score to select the top-N LEDs |
| 2. Automatic mask | `AutoCropFromMask.m` | Binarizes with **Otsu's threshold** and tries both polarities (bright or dark object). Each connected component is scored by `30·edge contact + 20·center distance + 3·\|log(aspect)\| + oversize penalty − 10·(contains center)`, and the best one is taken as the object. No manual threshold tuning when the mask type changes |
| 3. Analysis region | `Stereo.m` | Automatically picks the row with the most mask pixels (or a given row) → keeps only the **central `centerCropRatio` (20%)** of the valid span to remove normal distortion at curved edges |
| 4. Preprocessing | `Stereo.m` | Reads only the analysis row to save memory → clips saturation (> 0.95) and shadow (< 0.05) → **LED intensity normalization**: matches each LED's 95th-percentile intensity inside the mask to the median with a gain (prevents normals tilting to one side) → drops pixels with mean intensity < 0.02 |
| 5. Normal estimation | `NormalMap.m` | Stacks all valid pixels into an `[N × pixels]` matrix, **computes `pinv(L)` once**, and gets the normals and albedo of all pixels in one matrix product. Faster than a per-pixel loop with `inv(L'L)`, and SVD-based so it stays stable when light directions are biased |
| 6. Roughness metrics | `Stereo.m` | Besides the paper metric (Ra_dev_Nx), computes four groups for comparison: **A** adjacent-pixel difference (high frequency), **B** deviation from the mean normal (low frequency, paper metric), **C** Nz > 0.8 trust region, **D** FFT low/high-pass separation |
| 7. Output | `Stereo.m`, `GeneratePaperFigure.m` | Each run saves 9 figures and `Ra_result.txt` to `results/<timestamp>_<object>_row<row>_crop<ratio>/`. The paper figure aligns every sample on a **relative X axis centered on the object**, lays them out as a 4-column table, and writes `paper_metrics.csv` |

## Experimental setup

| Item | Details |
|---|---|
| Device | Surf.Finder-SF (dome housing + multi-directional lighting + top camera and lens) |
| Lighting | 8 white LEDs, about 45° apart in azimuth, zenith 33°–42° (calibrated, [`calibratedLight.txt`](calibratedLight.txt)) |
| Images | 2048 × 2048, 8-bit grayscale BMP, 8 images with one LED on at a time |
| Calibration tool | Chrome ball (`DataSet/chrome/`) |
| Samples | Level 1 hexagonal prism (glossy, smooth) · Level 2 cylinder (matte) · Level 3 cylinder (scratched top) |
| Analysis | One row per sample, central 20% of the valid span, Ra evaluation length L = 100 px |

| Device (Surf.Finder-SF) | Normal components Nx · Ny · Nz | Input image and analysis span (Level 3) |
|---|---|---|
| <img src="docs/images/hardware.png" width="260" alt="Device"> | <img src="docs/images/nx_concept.png" width="260" alt="Nx Ny Nz"> | <img src="docs/images/input_row_scratched.png" width="260" alt="Input row"> |
| Multi-directional LEDs inside the dome, camera and lens on top | Nx = left-right slope, Ny = up-down slope, Nz = toward the camera | Red line = analysis row, yellow = central 20% |

## Results

Both the Nx variation and Ra increased with roughness.

| Roughness | Sample | Row | Albedo mean (std) | **Ra (Nx deviation, paper metric)** | vs. Level 1 |
|---|---|---|---|---|---|
| Level 1 | Hexagonal prism (`hexagonalP`) | 945 | 0.951 (0.019) | **0.0208** | 1.0× |
| Level 2 | Cylinder (`circle`) | 920 | 0.852 (0.053) | **0.0613** | 3.0× |
| Level 3 | Scratched cylinder (`scratched_circle`) | 966 | 0.739 (0.170) | **0.2572** | 12.4× |

All values are in [`results/20260520_113444_paperFig_crop20/paper_metrics.csv`](results/20260520_113444_paperFig_crop20/paper_metrics.csv).

![Ra comparison](docs/images/ra_comparison.png)

![Paper figure](docs/images/paper_figure.png)

<p align="center"><a href="docs/OPC2026_poster.pdf"><img src="docs/images/poster.png" width="560" alt="OPC 2026 poster"></a></p>
<p align="center"><sub>OPC 2026 poster (click for PDF)</sub></p>

### Why the deviation-based metric

The mean of adjacent-pixel differences (|ΔNx|) reflects only **fine high-frequency texture**. With it, the scratched sample (0.0472) scores lower than the matte cylinder (0.0542), reversing the order: a scratch is a **broad, gradual slope change** spanning tens of pixels, which adjacent-pixel differences miss.

The **deviation from the mean normal (the actual Ra definition)** accumulates these large low-frequency undulations, so it ranks all three samples correctly and separates the scratched sample by 12.4×. This is why the deviation-based Ra was used in the paper.

## Quick start

**Requirements**: MATLAB (R2020b or later recommended), Image Processing Toolbox
(uses `graythresh`, `bwareaopen`, `regionprops`, `imgaussfilt`, `imfill`, `bwconncomp`)

Set the repository root as MATLAB's current folder, then run:

```matlab
% Single sample: all 8 LEDs, automatic row, central 20% only
raResult = Stereo('DataSet', 'scratched_circle', 8, 8, 0, 0.2);

% Reproduce paper Figure 1 (3 samples, 4-column table + CSV)
GeneratePaperFigure('DataSet', {'hexagonalP','circle','scratched_circle'}, {'1','2','3'}, 0, 0.2);

% Multi-sample comparison figures + CSV
RunComparison('DataSet', {'circle','scratched_circle'}, {'normal','scratch'}, 0, 0.2);
```

Data layout: `DataSet/chrome/chrome.{0..7}.bmp` + `chrome.mask.bmp`, and `DataSet/<objectName>/<objectName>.{0..7}.bmp` + `<objectName>.mask.bmp`. Image `k` is taken with only LED `k+1` on. Add a new sample by adding a folder with the same naming.

## File structure

| Path | Role |
|---|---|
| `Stereo.m` | Main pipeline (mask → preprocessing → normals → Ra → plots and saving) |
| `CalibrateLight.m` | Light-direction calibration from chrome-ball highlights |
| `NormalMap.m` | Normal and albedo estimation with a pinv matrix product |
| `AutoCropFromMask.m` | Automatic object mask with Otsu + component scoring |
| `GeneratePaperFigure.m` | 4-column paper figure and `paper_metrics.csv` |
| `RunComparison*.m` | Multi-sample comparison figures and CSV (default / common absolute X / relative X) |
| `calibratedLight*.txt` | Calibrated light directions (selected LEDs / all with scores) |
| `DataSet/` | Raw BMP images and masks of the chrome ball and 4 samples |
| `results/` | Runs used in the paper |
| `docs/` | Poster PDF and README figures |

## Limitations and future work

- Ra is in units of the normal component (dimensionless) and cannot be compared directly with µm Ra from a contact profilometer. Mapping it to µm with reference specimens is the next step.
- Only one row and the Nx component are used per sample. This can be extended to multi-row averaging or an areal roughness (Sa) using Ny as well.
- Assumes distant lights, an orthographic camera, and Lambertian reflectance. On glossy samples such as Level 1, specular highlights can distort the normals.
- Only three samples were tested; more statistical validation is needed.
- The Group D (FFT) computation in `Stereo.m` multiplies a row vector by a column-vector filter, which broadcasts into a matrix, so those values and `fig7` are for reference only. The paper metric (Group B) is not affected.

## References

1. R. J. Woodham, "Photometric method for determining surface orientation from multiple images," *Optical Engineering*, 19(1), 139–144, 1980.
2. K. Sushil, J. Ramkumar, and C. Chandraprakash, "Surface roughness analysis: A comprehensive review of measurement techniques, methodologies, and modeling," *Journal of Micromanufacturing*, 9(1), 107–130, 2026.

## Acknowledgements

This work was supported by the Regional Innovation System & Education (RISE) program through the Sejong RISE Center, funded by the Ministry of Education and Sejong City in 2026 (2026-RISE-08-002).

## Authors

- **Jihyeon Oh** (first author) · Department of Electronic and Electrical Convergence Engineering, Hongik University, Visual Intelligence Laboratory
- Co-authors: Heechan Hwang, Yubon Bak, Hanjin Cho (corresponding author)
