function [raResult] = Stereo(directory, objectName, numLights, numBest, targetRow, centerCropRatio)
% =========================================================================
% Stereo.m : Photometric Stereo 메인 드라이버 (1줄 프로파일 기반 Ra 측정)
%
% [이번 버전 주요 적용 사항]
%
%   1. AutoCropFromMask 통합 (마스크 자동 처리)
%      기존: 수동 임계값(>180) → 마스크 종류 바뀌면 오류
%      변경: Otsu 자동 임계값 + 밝기 방향 자동 판별 → 어떤 마스크든 대응
%
%   2. NormalMap pinv 방식 (속도/정밀도 향상)
%      기존: 픽셀 루프 + inv(L'L)
%      변경: 행렬 연산 1회 + pinv(L) → 수십~수백 배 빠름, 수치 안정
%
%   3. LED 밝기 정규화 (normalize_led_intensity)
%      업로드 코드에서 도입: LED별 광량 차이를 입력 단계에서 gain 보정
%      → normal이 한쪽으로 기우는 문제 완화
%
%   4. Group A/B/C/D Ra 계산 유지 (우리 코드 핵심)
%      Group B (편차 기반)가 스크래치 감지에 핵심 지표
%
%   5. 결과 저장: results/타임스탬프_row폴더 자동 생성
%      figure 1~9 PNG 저장 + Ra_result.txt 저장
%
%   6. 비교용 RunComparison() 스크립트와 연동 가능한 구조체 반환
%
%   7. [신규] centerCropRatio: 물체 중앙 일부 구간만 분석
%      기존: 마스크 내 유효 픽셀 전체를 분석 (물체 가장자리 포함)
%      변경: 유효 픽셀 구간 중 중앙 비율(0~1)만큼만 잘라서 분석
%      → 구 가장자리 법선 왜곡 없이 중앙부 품질만 평가 가능
%      예) 0.2 → 중앙 20%만 사용 (물체 폭이 500px이면 중앙 100px)
%
% 사용법:
%   raResult = Stereo('DataSet', 'circle', 8, 8)
%   raResult = Stereo('DataSet', 'circle', 8, 8, 920)
%   raResult = Stereo('DataSet', 'circle', 8, 8, 920, 0.2)   % 중앙 20%만
%   raResult = Stereo('DataSet', 'circle', 8, 8, 0,   0.3)   % 자동 row + 중앙 30%
%
% 출력:
%   raResult : struct (Ra 지표 전체 + 프로파일 데이터)
% =========================================================================

    clc; close all;

    %% ── 0. 기본값 설정 ───────────────────────────────────────────────────
    if nargin < 1, directory       = 'DataSet'; end
    if nargin < 2, objectName      = 'object';  end
    if nargin < 3, numLights       = 8;         end
    if nargin < 4, numBest         = numLights; end
    % targetRow: 0이면 마스크 기반 자동 선택
    if nargin < 5, targetRow       = 0;         end
    % centerCropRatio: 유효 픽셀 구간 중 중앙 몇 %만 분석할지 (0~1)
    %   1.0  → 전체 유효 구간 (기존 동작과 동일)
    %   0.2  → 중앙 20%만 (예: 유효폭 500px → 중앙 100px)
    %   0    → 기본값(1.0)으로 처리
    if nargin < 6 || centerCropRatio <= 0 || centerCropRatio > 1
        centerCropRatio = 1.0;
    end

    % ── 옵션 설정 ────────────────────────────────────────────────────────
    % LED 밝기 정규화: LED별 광량 차이를 입력 단계에서 보정
    % → normal이 한쪽으로 기우는 현상 완화 (업로드 코드에서 도입)
    ENABLE_LED_NORM    = true;
    LED_NORM_PCT       = 95;    % 각 LED 이미지 마스크 내 상위 밝기 기준 백분위

    if directory(end) ~= '/' && directory(end) ~= '\'
        directory = [directory '/'];
    end

    fprintf('========================================\n');
    fprintf(' Photometric Stereo (1-Line Profile Ra)\n');
    fprintf(' 경로: %s | 물체: %s\n', directory, objectName);
    fprintf(' LED: %d개 → 사용 %d개\n', numLights, numBest);
    if centerCropRatio < 1.0
        fprintf(' 중앙 크롭: %.0f%% (전체 유효폭 중 중앙만 분석)\n', centerCropRatio*100);
    end
    fprintf('========================================\n\n');

    %% ── 1. 광원 캘리브레이션 ─────────────────────────────────────────────
    fprintf('[Step 1] 광원 캘리브레이션...\n');
    chromeDir = [directory 'chrome'];
    [L_best, bestIdx] = CalibrateLight(chromeDir, numLights, numBest);

    %% ── 2. 마스크 로드 + AutoCropFromMask 자동 처리 ─────────────────────
    fprintf('[Step 2] 마스크 로드 (AutoCropFromMask)...\n');
    objDir = [directory objectName '/'];

    maskFile = [objDir objectName '.mask.bmp'];
    if ~exist(maskFile, 'file')
        maskFile = [objDir 'object.mask.bmp'];
    end
    if ~exist(maskFile, 'file')
        error('마스크 없음: %s', maskFile);
    end

    maskRaw = imread(maskFile);
    if size(maskRaw, 3) == 3
        maskRaw = maskRaw(:,:,1);
    end

    % [핵심 개선] AutoCropFromMask로 마스크 자동 처리
    % 기존: 수동 임계값(>180) + cropMask AND
    %   → 마스크 극성/종류 바뀌면 임계값 수동 조정, row=1 오류 발생
    % 변경: Otsu 임계값 자동 계산 + 밝기 방향(물체=밝음/어두움) 자동 판별
    [maskImage, ~, ~, ~] = AutoCropFromMask(maskRaw);
    maskImage = logical(maskImage);
    [nrows, ncols] = size(maskImage);

    fprintf('   원본 크기: %d x %d (유효 픽셀: %d)\n\n', ...
            ncols, nrows, sum(maskImage(:)));

    %% ── 3. 분석할 Row(행) 결정 ──────────────────────────────────────────
    if targetRow == 0
        rowCounts = sum(maskImage, 2);
        [~, targetRow] = max(rowCounts);
        fprintf('[Step 2-1] 분석 행 자동 선택: row = %d (마스크 픽셀 %d개)\n\n', ...
                targetRow, rowCounts(targetRow));
    else
        fprintf('[Step 2-1] 분석 행 지정: row = %d\n\n', targetRow);
    end

    rowMask = maskImage(targetRow, :);

    if sum(rowMask) < 10
        error('Row %d 유효 픽셀 부족(%d개). targetRow를 바꿔보세요.', ...
              targetRow, sum(rowMask));
    end

    %% ── 3-1. 중앙 크롭 적용 (centerCropRatio < 1.0 일 때) ───────────────
    % 유효 픽셀(마스크=true)의 열 인덱스를 구해서,
    % 그 구간의 중앙 centerCropRatio 비율만 남기고 나머지는 false로 만든다.
    %
    % 예) 유효 픽셀: col 200~700 (폭 500px), ratio=0.2
    %   → 중앙 100px: col 450~549 만 true
    validColsFull = find(rowMask);
    nValid        = numel(validColsFull);
    if centerCropRatio < 1.0
        cropLen   = max(1, round(nValid * centerCropRatio));
        cropStart = round((nValid - cropLen) / 2) + 1;   % 1-based 인덱스
        cropEnd   = cropStart + cropLen - 1;
        % 유효 픽셀 인덱스 중 중앙 구간만 남김
        keepCols  = validColsFull(cropStart:cropEnd);
        % rowMask를 중앙 구간만 true로 재작성
        rowMask_cropped        = false(size(rowMask));
        rowMask_cropped(keepCols) = true;
        fprintf('[Step 2-2] 중앙 크롭: 유효 %d px → 중앙 %.0f%% = %d px (col %d~%d)\n', ...
                nValid, centerCropRatio*100, cropLen, keepCols(1), keepCols(end));
        rowMask = rowMask_cropped;
    else
        fprintf('[Step 2-2] 중앙 크롭: OFF (전체 유효 %d px 사용)\n', nValid);
    end
    fprintf('\n');

    %% ── 4. 물체 이미지 로드 (targetRow 행만) ────────────────────────────
    fprintf('[Step 3] 이미지 로드 (row %d, %d개 LED)...\n', targetRow, numBest);

    images = zeros(1, ncols, numBest, 'double');

    for k = 1:numBest
        ledIdx = bestIdx(k) - 1;
        fname  = sprintf('%s%s.%d.bmp', objDir, objectName, ledIdx);
        if ~exist(fname, 'file')
            fname = sprintf('%sobject.%d.bmp', objDir, ledIdx);
        end
        if ~exist(fname, 'file')
            error('이미지 없음: %s', fname);
        end

        img = imread(fname);
        if size(img, 3) == 3, img = img(:,:,1); end

        % targetRow 행만 추출 (원본 해상도 그대로)
        images(1, :, k) = double(img(targetRow, :)) / 255.0;
        fprintf('   로드(row %d): %s\n', targetRow, fname);
    end

    % 포화/그림자 클리핑
    images(images > 0.95) = 0.95;
    images(images < 0.05) = 0;

    %% ── 4-1. LED 밝기 정규화 (업로드 코드에서 도입) ─────────────────────
    % LED마다 실제 광량이 다르면 normal이 한쪽으로 기울 수 있음
    % 각 LED 이미지의 마스크 내부 상위 pct% 밝기를 기준으로 gain 보정
    % → normal을 강제로 smoothing하는 것이 아니라 입력 광량만 보정
    [images, ledGain, ledRef] = normalize_led_intensity(images, rowMask, ...
                                    ENABLE_LED_NORM, LED_NORM_PCT);
    if ENABLE_LED_NORM
        fprintf('   LED 밝기 정규화: ON (p%d 기준=%.3f)\n', LED_NORM_PCT, ledRef);
        for k = 1:numBest
            fprintf('      LED%02d gain=%.4f\n', bestIdx(k), ledGain(k));
        end
    end

    % Shadow rejection: 평균 밝기 너무 낮은 픽셀 제거
    meanRow = mean(images(1,:,:), 3);
    rowMask = rowMask & (meanRow(1,:) > 0.02);
    fprintf('   Shadow Rejection 후 유효 픽셀: %d개\n\n', sum(rowMask));

    %% ── 5. NormalMap 계산 (pinv 행렬 연산) ──────────────────────────────
    % pinv 방식: 픽셀 루프 없이 행렬 연산 1회로 모든 픽셀 동시 계산
    % inv(L'L) 대비: 수치 안정, overconstrained(N>3) least-squares 보장
    fprintf('[Step 4] NormalMap 계산 (pinv 행렬 연산)...\n');
    [surfNormals_1row, albedo_1row] = NormalMap(images, L_best, rowMask);
    fprintf('\n');

    %% ── 6. 1D 프로파일 추출 ─────────────────────────────────────────────
    Nx_profile  = squeeze(surfNormals_1row(1, :, 1));
    Ny_profile  = squeeze(surfNormals_1row(1, :, 2));
    Nz_profile  = squeeze(surfNormals_1row(1, :, 3));
    alb_profile = squeeze(albedo_1row(1, :));

    % 마스크 바깥 NaN 처리 (그래프에서 자동으로 끊김)
    Nx_profile(~rowMask)  = NaN;
    Ny_profile(~rowMask)  = NaN;
    Nz_profile(~rowMask)  = NaN;
    alb_profile(~rowMask) = NaN;

    % 기울기 각도: θ = arccos(Nz)
    tiltAngle = acosd(max(-1, min(1, Nz_profile)));
    tiltAngle(~rowMask) = NaN;

    %% ── 7. Ra 계산 (4개 그룹) ───────────────────────────────────────────
    validNx    = Nx_profile(rowMask);
    validNy    = Ny_profile(rowMask);
    validNz    = Nz_profile(rowMask);
    validAngle = tiltAngle(rowMask);
    validAlb   = alb_profile(rowMask);
    validCols  = find(rowMask);

    % ── [Group A] 고주파 거칠기 (차분 기반) ──────────────────────────────
    % 인접 픽셀 간 순간 변화량 → 표면 미세 질감(high-frequency) 반영
    dNx    = abs(diff(validNx));
    dNy    = abs(diff(validNy));
    dAngle = abs(diff(validAngle));
    dAlb   = abs(diff(validAlb));

    Ra_Nx        = mean(dNx);
    Ra_Ny        = mean(dNy);
    Ra_angle     = mean(dAngle);
    Ra_combined  = mean(sqrt(dNx.^2 + dNy.^2));
    Ra_albedo_hf = mean(dAlb);

    % ── [Group B] 저주파 거칠기 (편차 기반) ──────────────────────────────
    % 전체 평균 법선으로부터의 편차 → 스크래치처럼 넓게 퍼진 큰 변형 반영
    % Group A만으로 스크래치를 구분 못하는 문제를 보완 (핵심 지표)
    mean_Nx  = mean(validNx);
    mean_Ny  = mean(validNy);
    mean_Alb = mean(validAlb);

    %Ra_dev_Nx       = mean(abs(validNx - mean_Nx));
    % 고정 평가 길이 L=100px 기준으로 Ra 계산 (논문용)
    L          = 100;
    center_idx = round(length(validNx) / 2);
    half       = floor(L / 2)
    eval_idx   = max(1, center_idx - half) : min(length(validNx), center_idx + half);
    eval_Nx    = validNx(eval_idx);
    Ra_dev_Nx  = mean(abs(eval_Nx - mean(eval_Nx)));      % ← 교체된 줄



    Ra_dev_Ny       = mean(abs(validNy - mean_Ny));
    Ra_dev_combined = mean(sqrt((validNx-mean_Nx).^2 + (validNy-mean_Ny).^2));
    Ra_dev_albedo   = mean(abs(validAlb - mean_Alb));

    % ── [Group C] Nz 신뢰구간 (Nz > 0.8) ────────────────────────────────
    % 카메라 정면을 바라보는 픽셀만 사용 → 구 가장자리 효과 제거
    nzMask = validNz > 0.8;
    if sum(nzMask) > 10
        dNx_nz    = abs(diff(validNx(nzMask)));
        dAngle_nz = abs(diff(validAngle(nzMask)));
        dAlb_nz   = abs(diff(validAlb(nzMask)));

        Ra_Nx_nz      = mean(dNx_nz);
        Ra_Ny_nz      = mean(abs(diff(validNy(nzMask))));
        Ra_angle_nz   = mean(dAngle_nz);
        Ra_albedo_nz  = mean(dAlb_nz);
        Ra_dev_Nx_nz  = mean(abs(validNx(nzMask) - mean(validNx(nzMask))));
        Ra_dev_Ny_nz  = mean(abs(validNy(nzMask) - mean(validNy(nzMask))));
        Ra_dev_alb_nz = mean(abs(validAlb(nzMask) - mean(validAlb(nzMask))));
    else
        Ra_Nx_nz = Ra_Nx; Ra_Ny_nz = Ra_Ny; Ra_angle_nz = Ra_angle;
        Ra_albedo_nz = Ra_albedo_hf;
        Ra_dev_Nx_nz = Ra_dev_Nx; Ra_dev_Ny_nz = Ra_dev_Ny;
        Ra_dev_alb_nz = Ra_dev_albedo;
    end

    % ── [Group D] FFT 주파수 분리 ─────────────────────────────────────────
    % 법선 프로파일을 저주파(스크래치)와 고주파(미세 질감)로 분리
    n_valid = length(validNx);
    F_Nx    = fft(validNx);
    cutoff  = max(2, floor(n_valid * 0.05));

    lp_filter = zeros(n_valid, 1);
    lp_filter(1:cutoff) = 1;
    lp_filter(end-cutoff+2:end) = 1;
    hp_filter = 1 - lp_filter;

    Nx_lowfreq  = real(ifft(F_Nx .* lp_filter));
    Nx_highfreq = real(ifft(F_Nx .* hp_filter));

    Ra_lowfreq  = mean(abs(Nx_lowfreq  - mean(Nx_lowfreq)));
    Ra_highfreq = mean(abs(Nx_highfreq - mean(Nx_highfreq)));

    % 출력
    fprintf('[Step 5] Ra 계산 결과 (row = %d):\n', targetRow);
    fprintf('  [Group A] 고주파 거칠기 (차분):\n');
    fprintf('   Ra_Nx=%.6f  Ra_Ny=%.6f  Ra_angle=%.4fdeg\n', Ra_Nx, Ra_Ny, Ra_angle);
    fprintf('   Ra_albedo_hf=%.6f\n', Ra_albedo_hf);
    fprintf('  [Group B] 저주파 거칠기 (편차) ← 스크래치 감지 핵심:\n');
    fprintf('   Ra_dev_Nx=%.6f  Ra_dev_Ny=%.6f\n', Ra_dev_Nx, Ra_dev_Ny);
    fprintf('   Ra_dev_combined=%.6f  Ra_dev_albedo=%.6f\n', Ra_dev_combined, Ra_dev_albedo);
    fprintf('  [Group C] Nz>0.8 신뢰구간 (%d개 픽셀):\n', sum(nzMask));
    fprintf('   Ra_Nx_nz=%.6f  Ra_dev_Nx_nz=%.6f\n', Ra_Nx_nz, Ra_dev_Nx_nz);
    fprintf('   Ra_dev_alb_nz=%.6f\n', Ra_dev_alb_nz);
    fprintf('  [Group D] FFT 분리 (cutoff=%d):\n', cutoff);
    fprintf('   Ra_lowfreq=%.6f  Ra_highfreq=%.6f\n\n', Ra_lowfreq, Ra_highfreq);

    %% ── 8. 결과 구조체 반환 ─────────────────────────────────────────────

    % ── 그래프 X축 범위 결정 (raResult에 저장하기 위해 여기서 계산) ──────
    % 크롭 적용 시: 크롭 구간만 확대 표시 (양쪽 여백 10px)
    % 크롭 미적용 시: 전체 이미지 폭
    XPAD = 10;
    if centerCropRatio < 1.0 && ~isempty(validCols)
        plotXLim = [max(1, validCols(1)-XPAD),  min(ncols, validCols(end)+XPAD)];
    else
        plotXLim = [1, ncols];
    end

    raResult.objectName      = objectName;
    raResult.targetRow       = targetRow;
    raResult.centerCropRatio = centerCropRatio;
    % Group A
    raResult.Ra_Nx           = Ra_Nx;
    raResult.Ra_Ny           = Ra_Ny;
    raResult.Ra_angle        = Ra_angle;
    raResult.Ra_combined     = Ra_combined;
    raResult.Ra_albedo_hf    = Ra_albedo_hf;
    % Group B
    raResult.Ra_dev_Nx       = Ra_dev_Nx;
    raResult.Ra_dev_Ny       = Ra_dev_Ny;
    raResult.Ra_dev_combined = Ra_dev_combined;
    raResult.Ra_dev_albedo   = Ra_dev_albedo;
    % Group C
    raResult.Ra_Nx_nz        = Ra_Nx_nz;
    raResult.Ra_Ny_nz        = Ra_Ny_nz;
    raResult.Ra_angle_nz     = Ra_angle_nz;
    raResult.Ra_albedo_nz    = Ra_albedo_nz;
    raResult.Ra_dev_Nx_nz    = Ra_dev_Nx_nz;
    raResult.Ra_dev_Ny_nz    = Ra_dev_Ny_nz;
    raResult.Ra_dev_alb_nz   = Ra_dev_alb_nz;
    % Group D
    raResult.Ra_lowfreq      = Ra_lowfreq;
    raResult.Ra_highfreq     = Ra_highfreq;
    % 프로파일 데이터
    raResult.profileNx       = Nx_profile;
    raResult.profileNy       = Ny_profile;
    raResult.profileNz       = Nz_profile;
    raResult.profileAlbedo   = alb_profile;
    raResult.tiltAngle       = tiltAngle;
    raResult.rowMask         = rowMask;
    raResult.Nx_lowfreq      = Nx_lowfreq;
    raResult.Nx_highfreq     = Nx_highfreq;
    raResult.validCols       = validCols;
    raResult.ncols           = ncols;
    raResult.ledGain         = ledGain;
    raResult.plotXLim        = plotXLim;   % 그래프 X축 범위 (크롭 시 확대 구간)

    %% ── 9. 결과 저장 폴더 생성 ──────────────────────────────────────────
    timestamp = datestr(now, 'yyyymmdd_HHMMSS');
    if centerCropRatio < 1.0
        resultDir = fullfile('results', sprintf('%s_%s_row%d_crop%02d', ...
                    timestamp, objectName, targetRow, round(centerCropRatio*100)));
    else
        resultDir = fullfile('results', sprintf('%s_%s_row%d', timestamp, objectName, targetRow));
    end
    mkdir(resultDir);
    fprintf('[Step 6] 결과 저장 폴더: %s\n', resultDir);

    %% ── 10. 시각화 및 저장 ──────────────────────────────────────────────
    fprintf('[Step 7] 시각화 및 저장...\n');
    xAxis = 1:ncols;

    % ── Fig 1: 입력 이미지 + 분석 행 ────────────────────────────────────
    fig1 = figure('Name', '1. Input + Target Row', 'Color', 'w');
    img_disp = imread(sprintf('%s%s.%d.bmp', objDir, objectName, bestIdx(1)-1));
    if size(img_disp,3)==3, img_disp=img_disp(:,:,1); end
    imshow(img_disp, []);
    hold on;
    line([1,ncols],[targetRow,targetRow],'Color','r','LineWidth',2);
    % 중앙 크롭 구간 표시 (크롭 적용 시 하이라이트)
    if centerCropRatio < 1.0
        cropCols = find(rowMask);
        if ~isempty(cropCols)
            x1c = cropCols(1); x2c = cropCols(end);
            patch([x1c x2c x2c x1c], ...
                  [targetRow-3 targetRow-3 targetRow+3 targetRow+3], ...
                  'yellow', 'FaceAlpha',0.5, 'EdgeColor','yellow','LineWidth',1.5);
        end
        title(sprintf('Input Image + 분석 Row (row=%d, 중앙%.0f%% 크롭 노란 구간)', ...
              targetRow, centerCropRatio*100));
    else
        title(sprintf('Input Image + 분석 Row (row=%d)', targetRow));
    end
    saveas(fig1, fullfile(resultDir, 'fig1_input_row.png'));

    % ── Fig 2: Surface Normal 1D 프로파일 ───────────────────────────────
    fig2 = figure('Name', '2. Surface Normal Profile', 'Color', 'w');
    hold on;
    plot(xAxis, Nx_profile, 'r-', 'LineWidth',1.5, 'DisplayName','Nx');
    plot(xAxis, Ny_profile, 'g-', 'LineWidth',1.5, 'DisplayName','Ny');
    plot(xAxis, Nz_profile, 'b-', 'LineWidth',1.5, 'DisplayName','Nz');
    yline(0,'k--','LineWidth',0.8);
    legend('Location','best'); grid on;
    xlabel('Column (px)'); ylabel('Normal Component');
    title(sprintf('Surface Normal Profile (row=%d)', targetRow));
    xlim(plotXLim); ylim([-1.1,1.1]);
    saveas(fig2, fullfile(resultDir, 'fig2_normal_profile.png'));

    % ── Fig 3: Tilt Angle 프로파일 ──────────────────────────────────────
    fig3 = figure('Name', '3. Tilt Angle', 'Color', 'w');
    plot(xAxis, tiltAngle, 'm-', 'LineWidth',1.5);
    grid on;
    xlabel('Column (px)'); ylabel('Tilt Angle (deg)');
    title(sprintf('Tilt Angle Profile (row=%d)  Ra_{angle}=%.4f°', targetRow, Ra_angle));
    xlim(plotXLim);
    saveas(fig3, fullfile(resultDir, 'fig3_tilt_angle.png'));

    % ── Fig 4: Albedo 프로파일 ──────────────────────────────────────────
    fig4 = figure('Name', '4. Albedo Profile', 'Color', 'w');
    plot(xAxis, alb_profile, 'k-', 'LineWidth',1.5);
    grid on;
    xlabel('Column (px)'); ylabel('Albedo (normalized)');
    title(sprintf('Albedo Profile (row=%d)', targetRow));
    xlim(plotXLim); ylim([0,1.1]);
    saveas(fig4, fullfile(resultDir, 'fig4_albedo_profile.png'));

    % ── Fig 5: dNx 거칠기 기여도 ────────────────────────────────────────
    fig5 = figure('Name', '5. dNx Roughness', 'Color', 'w');
    if length(validCols) > 1
        midCols = (validCols(1:end-1) + validCols(2:end)) / 2;
        bar(midCols, dNx, 'FaceColor',[0.2 0.5 0.8], 'EdgeColor','none');
    end
    grid on;
    xlabel('Column (px)'); ylabel('|dNx/dx|');
    title(sprintf('Nx 변화량 (고주파 거칠기)  Ra_{Nx}=%.6f', Ra_Nx));
    xlim(plotXLim);
    saveas(fig5, fullfile(resultDir, 'fig5_dNx_roughness.png'));

    % ── Fig 6: Ra Summary (전체 지표) ───────────────────────────────────
    fig6 = figure('Name', '6. Ra Summary', 'Color', 'w');
    axis off;
    y = 0.97; dy = 0.063;
    if centerCropRatio < 1.0
        text(0.02,y,sprintf('물체: %s  |  Row: %d  |  중앙 크롭: %.0f%% (col %d~%d)', ...
             objectName, targetRow, centerCropRatio*100, plotXLim(1)+XPAD, plotXLim(2)-XPAD), ...
             'FontSize',11,'FontWeight','bold');
    else
        text(0.02,y,sprintf('물체: %s  |  Row: %d', objectName, targetRow),'FontSize',12,'FontWeight','bold');
    end
    y=y-dy;
    text(0.02,y,'── [A] 고주파 거칠기 (차분) ──','FontSize',10,'Color',[0.2 0.2 0.8]); y=y-dy;
    text(0.02,y,sprintf('Ra_Nx        = %.6f', Ra_Nx),       'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_Ny        = %.6f', Ra_Ny),       'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_angle     = %.4f°', Ra_angle),   'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_albedo_hf = %.6f', Ra_albedo_hf),'FontSize',11); y=y-dy;
    text(0.02,y,'── [B] 저주파 거칠기 (편차) ← 스크래치 감지 핵심 ──','FontSize',10,'Color',[0.8 0.2 0.2]); y=y-dy;
    text(0.02,y,sprintf('Ra_dev_Nx       = %.6f', Ra_dev_Nx),      'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_dev_Ny       = %.6f', Ra_dev_Ny),      'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_dev_combined = %.6f', Ra_dev_combined),'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_dev_albedo   = %.6f', Ra_dev_albedo),  'FontSize',11); y=y-dy;
    text(0.02,y,'── [C] Nz>0.8 신뢰구간 ──','FontSize',10,'Color',[0.1 0.6 0.1]); y=y-dy;
    text(0.02,y,sprintf('Ra_Nx_nz      = %.6f', Ra_Nx_nz),    'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_dev_Nx_nz  = %.6f', Ra_dev_Nx_nz),'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_dev_alb_nz = %.6f', Ra_dev_alb_nz),'FontSize',11); y=y-dy;
    text(0.02,y,'── [D] FFT 주파수 분리 ──','FontSize',10,'Color',[0.6 0.2 0.6]); y=y-dy;
    text(0.02,y,sprintf('Ra_lowfreq  = %.6f  (스크래치/큰구조)', Ra_lowfreq), 'FontSize',11); y=y-dy;
    text(0.02,y,sprintf('Ra_highfreq = %.6f  (미세표면질감)',    Ra_highfreq),'FontSize',11);
    title('Ra Summary (All Indicators)');
    saveas(fig6, fullfile(resultDir, 'fig6_Ra_summary.png'));

    % ── Fig 7: FFT 주파수 분리 ──────────────────────────────────────────
    fig7 = figure('Name', '7. FFT Separation', 'Color', 'w');
    subplot(3,1,1);
    plot(validCols, validNx, 'b-', 'LineWidth',1);
    title('원본 Nx 프로파일'); ylabel('Nx'); grid on; xlim(plotXLim);

    subplot(3,1,2);
    plot(validCols, Nx_lowfreq, 'r-', 'LineWidth',1.5);
    title(sprintf('저주파 성분 (스크래치/큰구조)  Ra_{low}=%.6f', Ra_lowfreq));
    ylabel('Nx_{low}'); grid on; xlim(plotXLim);

    subplot(3,1,3);
    plot(validCols, Nx_highfreq, 'g-', 'LineWidth',1);
    title(sprintf('고주파 성분 (미세질감)  Ra_{high}=%.6f', Ra_highfreq));
    ylabel('Nx_{high}'); xlabel('Column (px)'); grid on; xlim(plotXLim);
    saveas(fig7, fullfile(resultDir, 'fig7_fft_separation.png'));

    % ── Fig 8: 편차 프로파일 (Group B 시각화) ───────────────────────────
    fig8 = figure('Name', '8. Deviation Profile', 'Color', 'w');
    devNx  = abs(validNx - mean_Nx);
    devAlb = abs(validAlb - mean_Alb);

    subplot(2,1,1);
    plot(validCols, devNx, 'r-', 'LineWidth',1);
    yline(Ra_dev_Nx,'k--',sprintf('Ra_{dev}=%.4f', Ra_dev_Nx),'LineWidth',1.5);
    title('Nx 편차 프로파일 (평균 법선 기준)');
    ylabel('|Nx - mean(Nx)|'); grid on; xlim(plotXLim);

    subplot(2,1,2);
    plot(validCols, devAlb, 'k-', 'LineWidth',1);
    yline(Ra_dev_albedo,'r--',sprintf('Ra_{alb}=%.4f', Ra_dev_albedo),'LineWidth',1.5);
    title('Albedo 편차 프로파일');
    ylabel('|Albedo - mean|'); xlabel('Column (px)'); grid on; xlim(plotXLim);
    saveas(fig8, fullfile(resultDir, 'fig8_deviation_profile.png'));

    % ── Fig 9: Nz 신뢰구간 시각화 ───────────────────────────────────────
    fig9 = figure('Name', '9. Nz Trust Region', 'Color', 'w');
    hold on;
    plot(validCols, validNz, 'b-', 'LineWidth',1, 'DisplayName','Nz');
    yline(0.8,'r--','LineWidth',1.5,'DisplayName','Nz=0.8 기준');
    nzCols = validCols(nzMask);
    if ~isempty(nzCols)
        patch([nzCols(1) nzCols(end) nzCols(end) nzCols(1)], ...
              [0 0 1.1 1.1],[0.8 1 0.8],'FaceAlpha',0.3,...
              'EdgeColor','none','DisplayName',sprintf('신뢰구간(%d px)',sum(nzMask)));
    end
    legend('Location','best'); grid on;
    xlabel('Column (px)'); ylabel('Nz');
    title(sprintf('Nz 신뢰구간 (%d/%d px)', sum(nzMask), length(nzMask)));
    xlim(plotXLim); ylim([0,1.1]);
    saveas(fig9, fullfile(resultDir, 'fig9_nz_trust_region.png'));

    % ── Ra 수치 텍스트 파일 저장 ─────────────────────────────────────────
    fidRa = fopen(fullfile(resultDir, 'Ra_result.txt'), 'w');
    fprintf(fidRa, '=== Ra Result ===\n');
    fprintf(fidRa, 'Object    : %s\n', objectName);
    fprintf(fidRa, 'Target Row: %d\n', targetRow);
    if centerCropRatio < 1.0
        cropCols = find(rowMask);
        fprintf(fidRa, 'Center Crop: %.0f%% (col %d~%d, %d px)\n\n', ...
                centerCropRatio*100, cropCols(1), cropCols(end), numel(cropCols));
    else
        fprintf(fidRa, 'Center Crop: OFF (전체 유효 구간)\n\n');
    end
    fprintf(fidRa, '[Group A] 고주파 거칠기 (차분 기반)\n');
    fprintf(fidRa, 'Ra_Nx        : %.6f\n', Ra_Nx);
    fprintf(fidRa, 'Ra_Ny        : %.6f\n', Ra_Ny);
    fprintf(fidRa, 'Ra_angle     : %.4f deg\n', Ra_angle);
    fprintf(fidRa, 'Ra_combined  : %.6f\n', Ra_combined);
    fprintf(fidRa, 'Ra_albedo_hf : %.6f\n\n', Ra_albedo_hf);
    fprintf(fidRa, '[Group B] 저주파 거칠기 (편차 기반) ← 스크래치 감지 핵심\n');
    fprintf(fidRa, 'Ra_dev_Nx       : %.6f\n', Ra_dev_Nx);
    fprintf(fidRa, 'Ra_dev_Ny       : %.6f\n', Ra_dev_Ny);
    fprintf(fidRa, 'Ra_dev_combined : %.6f\n', Ra_dev_combined);
    fprintf(fidRa, 'Ra_dev_albedo   : %.6f\n\n', Ra_dev_albedo);
    fprintf(fidRa, '[Group C] Nz>0.8 신뢰구간\n');
    fprintf(fidRa, 'Ra_Nx_nz      : %.6f\n', Ra_Nx_nz);
    fprintf(fidRa, 'Ra_Ny_nz      : %.6f\n', Ra_Ny_nz);
    fprintf(fidRa, 'Ra_angle_nz   : %.4f deg\n', Ra_angle_nz);
    fprintf(fidRa, 'Ra_albedo_nz  : %.6f\n', Ra_albedo_nz);
    fprintf(fidRa, 'Ra_dev_Nx_nz  : %.6f\n', Ra_dev_Nx_nz);
    fprintf(fidRa, 'Ra_dev_alb_nz : %.6f\n\n', Ra_dev_alb_nz);
    fprintf(fidRa, '[Group D] FFT 주파수 분리\n');
    fprintf(fidRa, 'Ra_lowfreq    : %.6f  (스크래치/큰구조)\n', Ra_lowfreq);
    fprintf(fidRa, 'Ra_highfreq   : %.6f  (미세질감)\n', Ra_highfreq);
    fclose(fidRa);

    fprintf('>> 완료! fig 1~9 + Ra_result.txt → %s\n', resultDir);
    fprintf('========================================\n');
end

%% =========================================================================
function [imagesOut, ledGain, refVal] = normalize_led_intensity(images, rowMask, enableFlag, pct)
% normalize_led_intensity
% LED별 광량 차이를 입력 단계에서 보정 (업로드 코드에서 도입)
%
% [원리]
%   각 LED 이미지에서 마스크 내부 상위 pct% 밝기값을 추출
%   → 모든 LED가 같은 기준값(중앙값)을 갖도록 gain 보정
%   → normal을 강제로 smoothing하는 것이 아닌 입력 광량만 조정
%
% 입력:
%   images     : [1 x ncols x N] 1행 이미지 스택
%   rowMask    : [1 x ncols] logical 마스크
%   enableFlag : 정규화 ON/OFF
%   pct        : 기준 백분위 (기본 95)
%
% 출력:
%   imagesOut  : 정규화된 이미지 스택
%   ledGain    : [N x 1] 각 LED의 gain 값
%   refVal     : 기준 밝기값 (중앙값)

    imagesOut = double(images);
    numImages = size(imagesOut, 3);
    ledGain   = ones(numImages, 1);
    refVal    = 1.0;

    if ~enableFlag
        return;
    end

    vals = zeros(numImages, 1);
    for k = 1:numImages
        row = imagesOut(1, :, k);
        v   = row(rowMask);
        v   = v(isfinite(v) & v > 0);
        if isempty(v)
            vals(k) = 0;
        else
            % pct 백분위 계산
            v = sort(v);
            idx = round((pct/100) * numel(v));
            idx = max(1, min(numel(v), idx));
            vals(k) = v(idx);
        end
    end

    good = vals > 0;
    if ~any(good)
        return;
    end

    refVal = median(vals(good));   % 기준값 = LED들의 중앙값
    for k = 1:numImages
        if vals(k) > 0
            ledGain(k) = refVal / vals(k);
            imagesOut(1,:,k) = imagesOut(1,:,k) * ledGain(k);
        end
    end

    % 정규화 후 클리핑 (0.95 이상 포화 방지)
    imagesOut(imagesOut > 0.95) = 0.95;
    imagesOut(imagesOut < 0)    = 0;
end