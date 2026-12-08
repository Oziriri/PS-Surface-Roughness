function [L_best, bestIdx] = CalibrateLight(directory, numLights, numBest)
% =========================================================================
% CalibrateLight.m : 크롬볼 기반 LED 광원 방향 캘리브레이션
%
% [변경 사항]
%   - 이번 리팩토링에서 이 파일은 수정 없음
%   - Stereo.m → NormalMap.m 파이프라인 변경과 무관하게 독립 동작
%   - 광원 캘리브레이션은 전체 이미지 기반이어야 하므로 리사이즈 제거 대상 아님
%
% [원리 요약]
%   크롬볼(거울 구)에 LED를 비추면 하이라이트(specular highlight)가 생김.
%   하이라이트 위치 → 구면 법선 N 계산 → 반사 법칙으로 광원 방향 L 역산.
%   L = 2(N·R)N - R   (R = 카메라 광축 방향 = [0,0,1])
%
% 사용법:
%   [L, idx] = CalibrateLight('DataSet/chrome', 8, 3)
%
% 입력:
%   directory  : 크롬볼 이미지 폴더 경로
%                파일명 규칙: chrome.0.bmp ~ chrome.(N-1).bmp, chrome.mask.bmp
%   numLights  : 전체 LED 개수 (기본 8)
%   numBest    : 신뢰도 상위 몇 개를 선별할지 (기본 3)
%
% 출력:
%   L_best  : [numBest x 3] 선별된 LED 광원 방향 벡터 (정규화됨)
%   bestIdx : [numBest x 1] 선별된 LED 번호 (1-based)
% =========================================================================

    if nargin < 2, numLights = 8; end
    if nargin < 3, numBest   = 3; end

    % 경로 끝에 슬래시 보장
    if directory(end) ~= '/' && directory(end) ~= '\'
        directory = [directory '/'];
    end

    %% ── 1. 마스크로 크롬볼 중심·반지름 계산 ─────────────────────────────
    maskFile = [directory 'chrome.mask.bmp'];
    if ~exist(maskFile, 'file')
        error('마스크 없음: %s', maskFile);
    end

    maskImg = imread(maskFile);
    if size(maskImg, 3) == 3
        maskImg = maskImg(:,:,1);   % 모노카메라: 첫 채널 그대로 사용
    end
    maskImg = double(maskImg);

    % ── 가장자리 노이즈 제거: 중앙 70% ROI만 사용 ──
    % 이미지 가장자리 15%씩 버림 → 렌즈 왜곡/반사 오류 방지
    [h, w] = size(maskImg);
    cropMask = zeros(h, w);
    yRange = floor(h*0.15):floor(h*0.85);
    xRange = floor(w*0.15):floor(w*0.85);
    cropMask(yRange, xRange) = 1;
    maskImg = double(maskImg) .* cropMask;

    % ── 이진화 및 노이즈 제거 ──
    BW = maskImg > 20;
    % 100px 미만 작은 덩어리 제거 (노이즈)
    BW = bwareaopen(BW, 100);

    % regionprops로 크롬볼 검출
    stats = regionprops(BW, 'Centroid', 'EquivDiameter', 'Area');

    if isempty(stats)
        error('크롬볼 인식 실패. 마스크 중앙에 물체가 있는지 확인하세요.');
    end

    % 가장 넓은 영역 = 크롬볼
    [~, maxIdx] = max([stats.Area]);
    xc     = stats(maxIdx).Centroid(1);      % 중심 X (열 방향)
    yc     = stats(maxIdx).Centroid(2);      % 중심 Y (행 방향)
    radius = stats(maxIdx).EquivDiameter/2;  % 반지름 (픽셀 단위)

    fprintf('   크롬볼 중심=(%.1f, %.1f)  반지름=%.1f px\n', xc, yc, radius);

    % ── 구 내부 ROI 마스크 ──
    % 0.75 반지름 이내만 사용: 가장자리는 반사 왜곡이 심하므로 배제
    [X, Y] = meshgrid(1:size(maskImg,2), 1:size(maskImg,1));
    sphereMask = ((X - xc).^2 + (Y - yc).^2) <= (radius * 0.75)^2;

    if radius < 5
        error('크롬볼 인식 실패. 마스크 이미지 확인 필요.');
    end

    %% ── 2. R 벡터 (카메라 광축 방향) ───────────────────────────────────
    % 카메라가 물체 정면을 바라본다고 가정 → R = [0, 0, 1]
    R = [0, 0, 1.0];

    %% ── 3. 전체 LED 캘리브레이션 ────────────────────────────────────────
    L_all = zeros(numLights, 3);    % 각 LED의 광원 방향
    score = zeros(numLights, 1);    % 신뢰도 점수
    valid = true(numLights, 1);     % 유효 여부 플래그

    for i = 1:numLights
        imgFile = sprintf('%schrome.%d.bmp', directory, i-1);
        if ~exist(imgFile, 'file')
            fprintf('   [경고] LED%d 파일 없음 → 건너뜀\n', i);
            valid(i) = false;
            continue;
        end

        img = imread(imgFile);
        if size(img, 3) == 3
            img = img(:,:,1);   % 모노: 첫 채널
        end
        img = double(img);

        % 가우시안 블러로 노이즈 감소 (sigma=2)
        img = imgaussfilt(img, 2);

        % 구 외부 픽셀 마스킹
        imgMasked = img;
        imgMasked(~sphereMask) = 0;

        % ── 하이라이트 검출 ──
        maxPix = max(imgMasked(:));
        % 최대 밝기의 95% 이상인 픽셀 = 하이라이트 영역
        highlightMask = imgMasked >= 0.95 * maxPix;
        % 작은 노이즈 blob 제거 (20px 미만)
        highlightMask = bwareaopen(highlightMask, 20);
        % morphological closing으로 하이라이트 blob 정리
        highlightMask = imclose(highlightMask, strel('disk', 5));

        stats = regionprops(highlightMask, 'Area');
        if isempty(stats)
            valid(i) = false;
            continue
        end

        % 가장 큰 blob만 선택 (복수 하이라이트 중 주 반사점)
        CC = bwconncomp(highlightMask);
        numPixels = cellfun(@numel, CC.PixelIdxList);
        [~, largestIdx] = max(numPixels);
        cleanMask = false(size(highlightMask));
        cleanMask(CC.PixelIdxList{largestIdx}) = true;
        highlightMask = cleanMask;

        % 하이라이트 중심 (가중 무게중심: 밝기를 가중치로 사용)
        [pRow, pCol] = find(highlightMask);
        nPeak   = size(pRow, 1);
        weights = double(imgMasked(highlightMask));
        px = sum(pCol .* weights) / sum(weights);   % 가중 X 중심 (열)
        py = sum(pRow .* weights) / sum(weights);   % 가중 Y 중심 (행)

        % 신뢰도 = 하이라이트 픽셀당 평균 밝기
        % → 하이라이트가 선명하고 좁을수록 점수 높음
        score(i) = sum(weights) / nPeak;

        % ── 디버깅용 시각화 ──
        figure(1); clf;
        imshow(imgMasked, []);
        hold on;
        plot(pCol, pRow, 'g.');
        plot(px, py, 'r+', 'MarkerSize', 20, 'LineWidth', 2);
        title(sprintf('LED %d Highlight', i));
        drawnow; pause(0.5);

        % ── 구면 법선 계산 ──
        % 하이라이트 중심 (px, py) → 구 중심 (xc, yc) 기준 상대 좌표
        % Ny 부호 반전: 이미지 좌표계(Y↓) → 수학 좌표계(Y↑) 변환
        Nx    =   px - xc;
        Ny    = -(py - yc);
        Nz_sq = radius^2 - Nx^2 - Ny^2;

        if Nz_sq <= 0
            % 하이라이트가 구 반지름 바깥 → 기하학적으로 불가능
            fprintf('   [경고] LED%d: 하이라이트 구 바깥 → 건너뜀\n', i);
            valid(i) = false;
            continue;
        end

        % 단위 구면 법선: /radius 로 정규화 (바이블 방식)
        normal = [Nx, Ny, sqrt(Nz_sq)] / radius;

        % ── 반사 법칙으로 광원 방향 역산 ──
        % 완전 반사: L = 2(N·R)N - R
        NR         = dot(normal, R);
        L_all(i,:) = 2 * NR * normal - R;
        % L 벡터 정규화 (단위 벡터)
        L_all(i,:) = L_all(i,:) / norm(L_all(i,:));

        fprintf('   LED%02d: 중심=(%.1f,%.1f) 피크=%3dpx  L=[%+.4f %+.4f %+.4f]\n', ...
                i, px, py, nPeak, L_all(i,1), L_all(i,2), L_all(i,3));
    end

    %% ── 4. 신뢰도 상위 numBest개 선별 ───────────────────────────────────
    % 유효하지 않은 LED는 점수 0으로 설정 후 정렬
    score(~valid) = 0;
    [~, idx] = sort(score, 'descend');
    bestIdx  = sort(idx(1:numBest));   % 오름차순 정렬 (LED 번호 순)
    L_best   = L_all(bestIdx, :);

    fprintf('\n>> 선별 LED: '); fprintf('%d ', bestIdx); fprintf('\n');
    for k = 1:numBest
        fprintf('   L%d = [%+.5f %+.5f %+.5f]\n', ...
                bestIdx(k), L_best(k,1), L_best(k,2), L_best(k,3));
    end

    %% ── 5. 결과 파일 저장 ────────────────────────────────────────────────
    % calibratedLight.txt: 선별된 LED만 저장 (NormalMap에서 사용)
    fid = fopen('calibratedLight.txt', 'w');
    fprintf(fid, '%d \n', numBest);
    for r = 1:numBest
        fprintf(fid, ' %10.5f %10.5f %10.5f \n', ...
                L_best(r,1), L_best(r,2), L_best(r,3));
    end
    fclose(fid);

    % calibratedLight_all.txt: 전체 LED 결과 저장 (디버깅용)
    fid2 = fopen('calibratedLight_all.txt', 'w');
    fprintf(fid2, '%d \n', numLights);
    for r = 1:numLights
        if valid(r)
            fprintf(fid2, ' %10.5f %10.5f %10.5f  (score=%.6f)\n', ...
                    L_all(r,1), L_all(r,2), L_all(r,3), score(r));
        else
            fprintf(fid2, '  0.00000  0.00000  0.00000  (INVALID)\n');
        end
    end
    fclose(fid2);

    fprintf('>> 저장 완료: calibratedLight.txt (%d개) / calibratedLight_all.txt (전체)\n\n', numBest);
end