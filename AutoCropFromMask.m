function [maskLogical, xc, yc, radius_px] = AutoCropFromMask(maskImg)
% =========================================================================
% AutoCropFromMask.m : 마스크 이미지에서 물체 영역 자동 검출
%
% [역할]
%   기존 Stereo.m의 수동 임계값(> 180) 방식을 대체.
%   마스크의 밝기 방향(물체=밝음 or 물체=어두움)을 자동 판별하고
%   이미지 중앙에 가장 가까운 연결 성분을 물체로 선택.
%
% [기존 방식의 문제]
%   maskImage = (maskDouble > 180)  ← 임계값을 수동으로 설정해야 함
%   → 마스크 종류가 바뀌면 오류 발생 (row=1 선택 문제 등)
%
% [이 함수의 해결 방법]
%   1. Otsu 알고리즘으로 임계값 자동 계산 (graythresh)
%   2. 밝은 쪽이 물체인 경우 / 어두운 쪽이 물체인 경우 둘 다 시도
%   3. 가장자리에 붙은 성분은 배경으로 감점
%   4. 이미지 중앙에 가장 가까운 성분을 물체로 최종 선택
%   → 어떤 마스크 종류든 자동 대응
%
% 입력:
%   maskImg  : [H x W] 또는 [H x W x 3] 마스크 이미지 (uint8 또는 double)
%
% 출력:
%   maskLogical : [H x W] logical — 물체 영역 마스크
%   xc          : 물체 중심 X (열 방향, px)
%   yc          : 물체 중심 Y (행 방향, px)
%   radius_px   : 물체 영역의 근사 반지름 (px)
% =========================================================================

    %% 1. 전처리
    if size(maskImg, 3) == 3
        maskImg = maskImg(:,:,1);   % 컬러면 첫 채널만 사용
    end
    maskImg = double(maskImg);
    [imgH, imgW] = size(maskImg);

    % 0~1 정규화
    minv = min(maskImg(:));
    maxv = max(maskImg(:));
    if maxv <= minv
        error('AutoCropFromMask: 마스크 대비가 없습니다.');
    end
    normMask = (maskImg - minv) / (maxv - minv);

    %% 2. 임계값 자동 계산 (Otsu 방법)
    % graythresh가 없으면 중간값 0.5 사용 (Toolbox 없는 환경 대응)
    if exist('graythresh', 'file') == 2
        th = graythresh(normMask);
    else
        th = 0.5;
    end

    %% 3. 밝은/어두운 두 방향 모두 시도
    brightMask = normMask > th;   % 밝은 쪽 = 물체 가정
    darkMask   = ~brightMask;     % 어두운 쪽 = 물체 가정

    [bestBright, scoreBright] = pick_best_component(brightMask, imgH, imgW);
    [bestDark,   scoreDark]   = pick_best_component(darkMask,   imgH, imgW);

    % 점수가 낮을수록 실제 물체일 가능성 높음
    if scoreDark < scoreBright
        maskLogical = bestBright == false | bestBright;  % 초기화
        maskLogical = bestDark;
        fprintf('   [AutoCropFromMask] 마스크 극성: 어두운 쪽이 물체\n');
    else
        maskLogical = bestBright;
        fprintf('   [AutoCropFromMask] 마스크 극성: 밝은 쪽이 물체\n');
    end

    %% 4. 내부 구멍 채우기 (안정화)
    if exist('imfill', 'file') == 2
        maskLogical = imfill(maskLogical, 'holes');
    end

    %% 5. 중심 및 반지름 계산
    [rows, cols] = find(maskLogical);
    if isempty(rows)
        error('AutoCropFromMask: 물체 영역을 찾지 못했습니다.');
    end

    x1 = min(cols); x2 = max(cols);
    y1 = min(rows); y2 = max(rows);

    xc        = (x1 + x2) / 2;
    yc        = (y1 + y2) / 2;
    radius_px = max(x2 - x1, y2 - y1) / 2;

    fprintf('   [AutoCropFromMask] 중심=(%.1f, %.1f), 반지름=%.1f px, 유효픽셀=%d\n', ...
            xc, yc, radius_px, nnz(maskLogical));
end

% =========================================================================
function [bestMask, bestScore] = pick_best_component(rawMask, imgH, imgW)
% 연결 성분 중 실제 물체에 가장 가까운 것을 선택
% score가 낮을수록 좋음 (가장자리 패널티 + 중앙 거리 기반)

    rawMask   = logical(rawMask);
    bestMask  = false(imgH, imgW);
    bestScore = inf;
    minArea   = max(20, round(0.001 * imgH * imgW));  % 최소 면적 (노이즈 제거)

    if ~exist('bwconncomp', 'file')
        % Image Processing Toolbox 없는 경우 전체를 하나의 성분으로 처리
        [rows, cols] = find(rawMask);
        if isempty(rows) || numel(rows) < minArea, return; end
        bestMask  = rawMask;
        cx = mean(cols); cy = mean(rows);
        x1 = min(cols); x2 = max(cols);
        y1 = min(rows); y2 = max(rows);
        edgeTouch = double(x1<=2) + double(y1<=2) + double(x2>=imgW-1) + double(y2>=imgH-1);
        centerDist = sqrt(((cx-imgW/2)/imgW)^2 + ((cy-imgH/2)/imgH)^2);
        bestScore = 30*edgeTouch + 20*centerDist;
        return;
    end

    cc = bwconncomp(rawMask, 8);
    if cc.NumObjects == 0, return; end

    for k = 1:cc.NumObjects
        pix  = cc.PixelIdxList{k};
        area = numel(pix);
        if area < minArea, continue; end

        candidate = false(imgH, imgW);
        candidate(pix) = true;

        [rows, cols] = ind2sub([imgH, imgW], pix);
        x1 = min(cols); x2 = max(cols);
        y1 = min(rows); y2 = max(rows);
        cx = mean(cols); cy = mean(rows);

        % 가장자리 접촉 패널티 (배경/테두리 선택 방지)
        edgeTouch = double(x1<=2) + double(y1<=2) + ...
                    double(x2>=imgW-1) + double(y2>=imgH-1);

        % 중앙 거리 패널티
        centerDist = sqrt(((cx-imgW/2)/imgW)^2 + ((cy-imgH/2)/imgH)^2);

        % 지나치게 큰 성분(전체 배경) 패널티
        areaRatio = area / (imgH * imgW);
        largePenalty = 0;
        if areaRatio > 0.85
            largePenalty = 40 * (areaRatio - 0.85);
        end

        % 가로세로 비율 패널티 (지나치게 긴 테두리 조각 방지)
        w = x2 - x1 + 1;
        h = y2 - y1 + 1;
        aspectPenalty = abs(log((w + eps) / (h + eps)));

        % 중앙 포함 보너스
        centerRow = round(imgH/2);
        centerCol = round(imgW/2);
        containsCenter = candidate(centerRow, centerCol);

        score = 30*edgeTouch + 20*centerDist + 3*aspectPenalty + largePenalty;
        if containsCenter
            score = score - 10;   % 중앙 포함 시 감점 (유리)
        end

        if score < bestScore
            bestScore = score;
            bestMask  = candidate;
        end
    end
end
