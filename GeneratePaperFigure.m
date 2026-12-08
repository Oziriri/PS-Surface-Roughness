function GeneratePaperFigure(directory, objectNames, labels, targetRows, centerCropRatio, objectPhotoPaths)
% =========================================================================
% GeneratePaperFigure.m : 논문용 결과 Figure 생성
%
% [레이아웃 구성 — 시편 수 × 4, 표 형식]
%   열 1 : Object        — 실제 물체 컬러 사진
%   열 2 : Input Image   — BMP 분석 이미지 + 빨간 Row 선 + 노란 크롭 구간
%   열 3 : Albedo Profile — 물체 중심 기준 상대 X축
%   열 4 : Nx Profile    — 물체 중심 기준 상대 X축
%
% 컬러 사진 경로 탐색 순서 (objectPhotoPaths 미지정 시):
%   directory/objectName/objectName_color.{jpg,png}
%   directory/objectName/objectName_photo.{jpg,png}
%   directory/objectName/objectName.{jpg,png}
%
% 사용법:
%   GeneratePaperFigure('DataSet', ...
%       {'hexagonIP','circle','scratched_circle'}, ...
%       {'1','2','3'}, 0, 0.2)
%
%   % 컬러 사진 경로 직접 지정
%   GeneratePaperFigure('DataSet', ...
%       {'hexagonIP','circle','scratched_circle'}, ...
%       {'1','2','3'}, 0, 0.2, ...
%       {'photos/hex.jpg','photos/cyl.jpg','photos/scratch.jpg'})
%
% 입력:
%   directory        : 데이터 폴더 경로
%   objectNames      : 시편 폴더명 cell array
%   labels           : 시편 행 레이블 cell array
%   targetRows       : 분석 행 (0이면 Stereo 내부 자동 결정)
%   centerCropRatio  : 중앙 크롭 비율 (0~1)
%   objectPhotoPaths : (선택) 컬러 사진 경로 cell array
% =========================================================================

    %% 기본값
    if nargin < 1, directory       = 'DataSet'; end
    if nargin < 2, objectNames     = {'circle','scratched_circle'}; end
    if nargin < 3, labels          = objectNames; end
    if nargin < 4, targetRows      = zeros(1, numel(objectNames)); end
    if nargin < 5 || centerCropRatio <= 0 || centerCropRatio > 1
        centerCropRatio = 1.0;
    end
    if nargin < 6, objectPhotoPaths = {}; end

    if ischar(objectNames),      objectNames      = {objectNames};      end
    if ischar(labels),           labels           = {labels};           end
    if ischar(objectPhotoPaths), objectPhotoPaths = {objectPhotoPaths}; end

    numObj = numel(objectNames);

    % 논문용 색상 팔레트
    colorMat = [0.20 0.40 0.80;
                0.85 0.20 0.20;
                0.10 0.65 0.30;
                0.80 0.50 0.10;
                0.60 0.20 0.70];
    colorMat = colorMat(1:min(numObj, size(colorMat,1)), :);

    fprintf('========================================\n');
    fprintf(' GeneratePaperFigure: %d개 시편\n', numObj);
    fprintf(' 열1:Object | 열2:Input | 열3:Albedo | 열4:Nx\n');
    if centerCropRatio < 1.0
        fprintf(' 중앙 크롭: %.0f%%\n', centerCropRatio * 100);
    end
    fprintf('========================================\n\n');

    %% 1. Stereo() 실행
    results = cell(numObj, 1);
    for k = 1:numObj
        fprintf('[%d/%d] %s 처리 중...\n', k, numObj, objectNames{k});
        try
            row_k = targetRows(min(k, end));
            results{k} = Stereo(directory, objectNames{k}, 8, 8, row_k, centerCropRatio);
            fprintf('  → 완료 (row=%d)\n', results{k}.targetRow);
        catch ME
            fprintf('[경고] %s 실패: %s\n', objectNames{k}, ME.message);
            results{k} = [];
        end
    end

    %% 저장 폴더
    timestamp = datestr(now, 'yyyymmdd_HHMMSS');
    if centerCropRatio < 1.0
        outDir = fullfile('results', sprintf('%s_paperFig_crop%02d', ...
                 timestamp, round(centerCropRatio * 100)));
    else
        outDir = fullfile('results', sprintf('%s_paperFig', timestamp));
    end
    mkdir(outDir);
    fprintf('\n[저장 폴더] %s\n', outDir);

    validIdx = find(~cellfun(@isempty, results));
    if isempty(validIdx)
        fprintf('[오류] 처리된 시편이 없습니다.\n');
        return;
    end

    %% 2. 상대좌표 계산
    relHalfWidths = zeros(numel(validIdx), 1);
    for i = 1:numel(validIdx)
        k  = validIdx(i);
        vc = results{k}.validCols;
        vcCenter = (vc(1) + vc(end)) / 2;
        results{k}.relCols  = vc - vcCenter;
        results{k}.vcCenter = vcCenter;
        relHalfWidths(i)    = (vc(end) - vc(1)) / 2;
        fprintf('[상대좌표] %s: 중심=col %.0f, 범위 ±%.0f px\n', ...
                results{k}.objectName, vcCenter, relHalfWidths(i));
    end

    XPAD          = 10;
    commonHalf    = max(relHalfWidths) + XPAD;
    commonRelXLim = [-commonHalf, commonHalf];
    fprintf('\n[공통 상대 X축] ±%.0f px\n\n', commonHalf);

    %% 3. Figure 레이아웃 — 겹침 없는 수동 axes 배치
    % ----------------------------------------------------------------
    % Figure 크기: 픽셀 단위 (화면 해상도 독립적으로 충분히 크게)
    FIG_W = 1600;
    FIG_H = 360 * numObj + 100;   % 행당 360px + 상단 제목 여유

    figH = figure(30); clf;
    set(figH, 'Name', 'GeneratePaperFigure', 'Color', 'w');
    set(figH, 'Units', 'pixels', 'Position', [30 30 FIG_W FIG_H]);

    % ── 정규화 좌표 레이아웃 파라미터 ──────────────────────────────
    % 전체 여백
    LEFT   = 0.055;   % 행 레이블 공간 포함
    RIGHT  = 0.015;
    TOP    = 0.06;    % 전체 제목 공간
    BOTTOM = 0.04;

    % 열 간 수평 간격 / 행 간 수직 간격
    H_GAP = 0.018;
    V_GAP = 0.07;    % 행 간격 (그래프 제목 추가로 여유 확보)

    % 사용 가능한 전체 폭·높이
    totalW = 1 - LEFT - RIGHT;
    totalH = 1 - TOP  - BOTTOM;

    % 행 높이 (V_GAP 포함)
    rowH = (totalH - V_GAP * (numObj - 1)) / numObj;

    % 열 너비 비율: [Object, Input, Albedo, Nx]
    colRatio = [1.05, 1.05, 1.85, 1.85];
    colRatio = colRatio / sum(colRatio);
    nCols    = numel(colRatio);
    colW     = colRatio * (totalW - H_GAP * (nCols - 1));

    % 각 열 시작 x 좌표
    colX = zeros(1, nCols);
    colX(1) = LEFT;
    for c = 2:nCols
        colX(c) = colX(c-1) + colW(c-1) + H_GAP;
    end

    % 열 제목 레이블 (첫 행에만 표시)
    colTitles = {'오브젝트 형상', '2D Input Images', 'Albedo Profile', 'Surface Normal'};

    % ── 열 제목 axes (더미 — 텍스트 전용) ─────────────────────────
    % 첫 행의 각 axes title로 처리하므로 별도 axes 불필요
    % (아래 루프에서 k==1 일 때 title() 호출)

    %% 4. 행×열 axes 생성 및 플롯
    for k = 1:numObj
        color_k = colorMat(min(k, size(colorMat,1)), :);
        r = results{k};

        % 행 y 좌표: 위에서 아래로 (MATLAB y는 아래→위이므로 반전)
        rowY = 1 - TOP - k * rowH - (k - 1) * V_GAP;

        for c = 1:nCols
            % ── axes 생성 ──────────────────────────────────────────
            pos = [colX(c), rowY, colW(c), rowH];
            ax  = axes('Units', 'normalized', 'Position', pos); %#ok<LAXES>

            % 열 제목: 첫 행(k==1)에만 표시
            if k == 1
                title(ax, colTitles{c}, 'FontSize', 12, 'FontWeight', 'bold');
            end

            switch c
                %% ── 열 1: Object 컬러 사진 ──────────────────────
                case 1
                    photoLoaded = false;

                    % 후보 경로 목록
                    candidates = {};
                    if ~isempty(objectPhotoPaths) && k <= numel(objectPhotoPaths)
                        candidates{end+1} = objectPhotoPaths{k};
                    end
                    exts  = {'.jpg','.jpeg','.png','.bmp'};
                    sufxs = {'_color','_photo','_real',''};
                    for s = sufxs
                        for e = exts
                            candidates{end+1} = fullfile(directory, objectNames{k}, ...
                                [objectNames{k}, s{1}, e{1}]); %#ok<AGROW>
                        end
                    end

                    for p = 1:numel(candidates)
                        if isfile(candidates{p})
                            try
                                photoImg = imread(candidates{p});
                                imshow(photoImg, [], 'Parent', ax);
                                photoLoaded = true;
                                break;
                            catch
                            end
                        end
                    end

                    if ~photoLoaded
                        axis(ax, 'off');
                        text(0.5, 0.5, sprintf('No photo\n(%s)', objectNames{k}), ...
                             'HorizontalAlignment', 'center', ...
                             'VerticalAlignment',   'middle', ...
                             'FontSize', 9, 'Color', [0.5 0.5 0.5], 'Parent', ax);
                    end

                    set(ax, 'Box', 'on', 'LineWidth', 0.8, ...
                            'XColor', [0 0 0], 'YColor', [0 0 0]);

                    % 행 레이블 (맨 왼쪽)
                    ylabel(ax, labels{k}, ...
                           'FontSize', 12, 'FontWeight', 'bold', 'Rotation', 90);

                %% ── 열 2: Input Image + Row + Crop ──────────────
                case 2
                    if ~isempty(r)
                        try
                            imgPath = sprintf('%s/%s/%s.%d.bmp', ...
                                      directory, r.objectName, r.objectName, 0);
                            img = imread(imgPath);
                            if size(img, 3) == 3, img = img(:,:,1); end
                            nR = size(img, 1);
                            nC = size(img, 2);

                            imshow(img, [], 'Parent', ax);
                            hold(ax, 'on');

                            % 빨간 분석 Row
                            line(ax, [1, nC], [r.targetRow, r.targetRow], ...
                                 'Color', 'r', 'LineWidth', 1.8);

                            % 노란 크롭 구간
                            if centerCropRatio < 1.0
                                cL = round(nC * (1 - centerCropRatio) / 2) + 1;
                                cR = round(nC * (1 + centerCropRatio) / 2);
                                % Row 위 노란 강조선
                                line(ax, [cL, cR], [r.targetRow, r.targetRow], ...
                                     'Color', [1 0.92 0], 'LineWidth', 3.5);
                                % 좌우 경계 노란 점선
                                line(ax, [cL, cL], [1, nR], ...
                                     'Color', [1 0.92 0], 'LineWidth', 1.0, 'LineStyle', '--');
                                line(ax, [cR, cR], [1, nR], ...
                                     'Color', [1 0.92 0], 'LineWidth', 1.0, 'LineStyle', '--');
                            end

                            hold(ax, 'off');

                            % 이미지 상단 소형 정보 제목
                            infoStr = sprintf('Input Image \\bullet %s  Row=%d', ...
                                              r.objectName, r.targetRow);
                            if centerCropRatio < 1.0
                                infoStr = sprintf('%s, Crop=%.0f%%', infoStr, centerCropRatio*100);
                            end
                            title(ax, infoStr, 'FontSize', 7, 'Interpreter', 'tex');

                        catch ME_img
                            fprintf('[경고] Input 이미지 실패 (%s): %s\n', ...
                                    objectNames{k}, ME_img.message);
                            axis(ax, 'off');
                            text(0.5, 0.5, 'Image not found', ...
                                 'HorizontalAlignment','center','Parent', ax, ...
                                 'FontSize', 9, 'Color', [0.5 0.5 0.5]);
                        end
                    else
                        axis(ax, 'off');
                    end

                    set(ax, 'Box', 'on', 'LineWidth', 0.8, ...
                            'XColor', [0 0 0], 'YColor', [0 0 0]);

                %% ── 열 3: Albedo Profile ─────────────────────────
                case 3
                    if ~isempty(r)
                        vAlb = r.profileAlbedo(r.rowMask);
                        if ~isempty(vAlb)
                            plot(ax, r.relCols, vAlb, 'Color', color_k, 'LineWidth', 1.0);
                            hold(ax, 'on');
                            xline(ax, 0, ':', 'Color', [0.55 0.55 0.55], 'LineWidth', 0.8);
                            hold(ax, 'off');

                            grid(ax, 'on');
                            set(ax, 'GridAlpha', 0.3, 'Box', 'on', 'LineWidth', 0.8);
                            xlim(ax, commonRelXLim);
                            ylim(ax, [0, 1.1]);
                            xlabel(ax, '물체 중심 기준 거리 (px)', 'FontSize', 9);
                            ylabel(ax, 'Albedo', 'FontSize', 9);

                            text(ax, 0.03, 0.22, ...
                                 sprintf('mean=%.3f\nstd=%.3f', mean(vAlb), std(vAlb)), ...
                                 'Units','normalized','FontSize', 9, ...
                                 'Color', color_k, 'VerticalAlignment','bottom');
                        else
                            axis(ax, 'off');
                        end
                    else
                        axis(ax, 'off');
                    end

                %% ── 열 4: Nx Profile ─────────────────────────────
                case 4
                    if ~isempty(r)
                        vNx = r.profileNx(r.rowMask);
                        if ~isempty(vNx)
                            plot(ax, r.relCols, vNx, 'Color', color_k, 'LineWidth', 1.0);
                            hold(ax, 'on');
                            yline(ax, 0, '--', 'Color', [0.4 0.4 0.4], 'LineWidth', 0.8);
                            xline(ax, 0, ':',  'Color', [0.55 0.55 0.55], 'LineWidth', 0.8);
                            hold(ax, 'off');

                            grid(ax, 'on');
                            set(ax, 'GridAlpha', 0.3, 'Box', 'on', 'LineWidth', 0.8);
                            xlim(ax, commonRelXLim);
                            ylim(ax, [-1.1, 1.1]);
                            xlabel(ax, '물체 중심 기준 거리 (px)', 'FontSize', 9);
                            ylabel(ax, 'Nx', 'FontSize', 9);

                            text(ax, 0.97, 0.95, ...
                                 sprintf('Ra_{Nx}=%.4f', r.Ra_Nx), ...
                                 'Units','normalized','FontSize', 9, ...
                                 'Color', color_k, ...
                                 'HorizontalAlignment','right', ...
                                 'VerticalAlignment','top', ...
                                 'Interpreter','tex');
                        else
                            axis(ax, 'off');
                        end
                    else
                        axis(ax, 'off');
                    end

            end % switch c
        end % for c
    end % for k

    %% 전체 제목 (annotation으로 최상단 배치)
    if centerCropRatio < 1.0
        titleStr = sprintf('Surface Analysis  [상대 X축: ±%.0f px, Crop %.0f%%]', ...
                           commonHalf, centerCropRatio*100);
    else
        titleStr = sprintf('Surface Analysis  [상대 X축: ±%.0f px]', commonHalf);
    end
    annotation(figH, 'textbox', [0 0.97 1 0.03], ...
               'String', titleStr, ...
               'HorizontalAlignment', 'center', ...
               'VerticalAlignment',   'top', ...
               'FontSize', 13, 'FontWeight', 'bold', ...
               'EdgeColor', 'none', 'BackgroundColor', 'none');

    %% 저장
    outPath = fullfile(outDir, 'PaperFigure_4col.png');
    print(figH, outPath, '-dpng', '-r150');   % print 사용으로 레이아웃 보존
    fprintf('\n[완료] Figure 저장: %s\n', outPath);

    %% CSV 저장
    try
        fid = fopen(fullfile(outDir, 'paper_metrics.csv'), 'w');
        fprintf(fid, ['Label,Object,Row,vcCenter,' ...
                      'Albedo_mean,Albedo_std,' ...
                      'Ra_Nx,Ra_Ny,Ra_albedo_hf,' ...
                      'Ra_dev_Nx,Ra_dev_Ny,Ra_dev_combined\n']);
        for k = 1:numObj
            if isempty(results{k})
                fprintf(fid, '%s,%s,FAILED\n', labels{k}, objectNames{k});
                continue;
            end
            r    = results{k};
            vAlb = r.profileAlbedo(r.rowMask);
            fprintf(fid, '%s,%s,%d,%.0f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f,%.6f\n', ...
                    labels{k}, r.objectName, r.targetRow, r.vcCenter, ...
                    mean(vAlb), std(vAlb), ...
                    r.Ra_Nx, r.Ra_Ny, r.Ra_albedo_hf, ...
                    r.Ra_dev_Nx, r.Ra_dev_Ny, r.Ra_dev_combined);
        end
        fclose(fid);
        fprintf('[완료] CSV 저장\n');
    catch ME_csv
        fprintf('[경고] CSV 저장 실패: %s\n', ME_csv.message);
    end

    fprintf('\n>> GeneratePaperFigure 완료! → %s\n', outDir);
    fprintf('========================================\n');
end