function [surfNormals, albedo] = NormalMap(images, lightMatrix, maskInput)
% =========================================================================
% NormalMap.m : 법선 맵 생성 (pinv 행렬 연산 방식 - 고속/고정밀)
%
% [주요 변경 사항 - 이번 버전]
%   1. 계산 방식: 픽셀 루프 → 행렬 연산으로 전면 교체
%      기존: for i / for j 루프로 픽셀 하나씩 PixelNormal() 호출
%      변경: 유효 픽셀 전체를 [numImages x numPixels] 행렬로 묶어
%            pinv(L) * I 한 번의 행렬 곱으로 모든 픽셀 동시 계산
%      속도: 픽셀 수에 비례해서 수십~수백 배 빠름
%
%   2. 법선 계산 방식: inv(L'L) → pinv(L) 로 교체
%      기존: g = inv(L'*L) * (L'*I)  [정규방정식]
%      변경: G = pinv(L) * I          [유사역행렬, SVD 기반]
%
%      pinv 우위 이유:
%        - inv(L'L)은 조명 방향이 편향될 때 수치 오차 폭발
%        - pinv는 SVD 기반으로 rank deficiency 자동 처리
%        - 8개 LED (N>3, overconstrained) 에서 true least-squares 보장
%        - pinv(L)은 한 번만 계산하면 모든 픽셀에 재사용
%
%   3. 1행 슬라이스 / 전체 이미지 모두 동작 (범용)
%   4. maskInput: 1D 벡터 또는 2D 행렬 모두 수용
%
% 입력:
%   images      : [nrows x ncols x N] 이미지 스택 (double, 0~1 정규화)
%   lightMatrix : [N x 3] 캘리브레이션된 조명 방향 벡터
%   maskInput   : [nrows x ncols] logical 또는 [1 x ncols] 1D 벡터
%
% 출력:
%   surfNormals : [nrows x ncols x 3] 법선 벡터 맵
%   albedo      : [nrows x ncols]     반사율 맵 (정규화됨)
% =========================================================================

    %% 0. 입력 크기 파악
    [nrows, ncols, numImages] = size(images);

    if size(lightMatrix, 1) ~= numImages
        error('조명 행렬 행 수(%d)와 이미지 수(%d) 불일치', ...
              size(lightMatrix,1), numImages);
    end

    %% 1. maskInput 형식 통일 (1D → 2D)
    if isvector(maskInput)
        maskImage = reshape(maskInput, 1, []);
        if size(maskImage, 2) ~= ncols
            error('maskInput 열 수(%d)와 images 열 수(%d) 불일치', ...
                  size(maskImage,2), ncols);
        end
    else
        maskImage = maskInput;
    end
    maskImage = logical(maskImage);

    %% 2. 출력 배열 초기화 (기본값: 정면 법선 [0,0,1])
    surfNormals        = zeros(nrows, ncols, 3);
    surfNormals(:,:,3) = 1.0;
    albedo             = zeros(nrows, ncols);

    fprintf('   [NormalMap] %d x %d px, 조명 %d개, pinv 행렬 연산...\n', ...
            ncols, nrows, numImages);

    %% 3. 유효 픽셀 인덱스 추출
    pixIdx = find(maskImage);
    numPix = numel(pixIdx);

    if numPix == 0
        warning('NormalMap: 마스크 내 유효 픽셀 없음. 기본값 반환.');
        return;
    end

    %% 4. 이미지 행렬 구성 [numImages x numPix]
    % 기존: 픽셀마다 루프로 squeeze(images(i,j,:)) 호출
    % 변경: reshape으로 한 번에 전체 행렬 구성 → MATLAB BLAS 최적화 적용
    imgFlat = reshape(images, [], numImages);   % [nrows*ncols x numImages]
    I = imgFlat(pixIdx, :)';                    % [numImages x numPix]

    %% 5. pinv 기반 법선 계산 (핵심 변경)
    % 모델: I = L * G,  G = rho * N
    %   I: [numImages x numPix]
    %   L: [numImages x 3]
    %   G: [3 x numPix] — 각 열이 한 픽셀의 g 벡터
    %
    % G = pinv(L) * I
    %   pinv(L): [3 x numImages], SVD 기반, 한 번만 계산
    %   → 모든 픽셀을 행렬 곱 한 번으로 동시 처리
    L  = double(lightMatrix);
    Lp = pinv(L);        % [3 x numImages] — SVD 기반 유사역행렬
    G  = Lp * I;         % [3 x numPix]   — 전체 픽셀 동시 계산

    %% 6. 반사율 및 법선 정규화
    R = sqrt(sum(G.^2, 1));           % [1 x numPix] 반사율
    intensityNorm = sqrt(sum(I.^2, 1)); % [1 x numPix] 밝기 총량

    % 신뢰 픽셀 필터: 반사율과 밝기 둘 다 임계값 이상이어야 유효
    good = (R > 1e-9) & (intensityNorm > 1e-6);

    % 법선 정규화: N = g / ||g|| (good 픽셀만)
    N = zeros(3, numPix);
    N(:, good) = G(:, good) ./ R(good);

    %% 7. 결과를 2D 맵으로 복원
    Nx_map = zeros(nrows, ncols);
    Ny_map = zeros(nrows, ncols);
    Nz_map = zeros(nrows, ncols);
    A_map  = zeros(nrows, ncols);

    Nx_map(pixIdx) = N(1, :);
    Ny_map(pixIdx) = N(2, :);
    Nz_map(pixIdx) = N(3, :);
    A_map(pixIdx)  = R;

    % 실패 픽셀은 정면 법선 [0,0,1]로 복원
    failIdx = pixIdx(~good);
    Nz_map(failIdx) = 1.0;
    A_map(failIdx)  = 0.0;

    surfNormals(:,:,1) = Nx_map;
    surfNormals(:,:,2) = Ny_map;
    surfNormals(:,:,3) = Nz_map;
    albedo = A_map;

    %% 8. 반사율 정규화 (최대값 = 1)
    maxval = max(albedo(:));
    if maxval > 0
        albedo = albedo / maxval;
    end

    fprintf('   [NormalMap] 완료! 유효: %d / 전체: %d px (실패: %d)\n', ...
            nnz(good), numPix, numPix - nnz(good));
end