function RunComparison_RelativeX(directory, objectNames, labels, targetRows, centerCropRatio)
% =========================================================================
% RunComparison_RelativeX.m : 복수 시편 비교 — 방법 1: 물체 중심 기준 상대 X축
%
% [X축 통일 방식]
%   각 시편의 유효 픽셀 구간 중앙을 0으로 정렬한 상대좌표(px)를 사용.
%   물체가 이미지 어디에 있든 중심이 항상 0으로 맞춰짐.
%
%   예) 시편1 col 930~1110 → 중심 1020 → 상대좌표 -90 ~ +90
%       시편2 col 880~1120 → 중심 1000 → 상대좌표 -120 ~ +120
%       시편3 col 800~1060 → 중심  930 → 상대좌표 -130 ~ +130
%   → 공통 X축: [-130, +130] (가장 넓은 시편 기준)
%
%   장점: 물체 중심 정렬로 직관적 비교, 빈 공간 없음
%   단점: 절대 픽셀 좌표 정보 손실 (이미지에서 어느 위치인지 추적 불가)
%
% 사용법:
%   RunComparison_RelativeX('DataSet', {'circle','scratched_circle','rough'}, ...
%                           {'정상','스크래치','거침'}, 0, 0.3)
%
% 입력:
%   directory        : 데이터 폴더 경로
%   objectNames      : 시편 폴더명 cell array
%   labels           : 시편 표시 이름 cell array
%   targetRows       : 분석 행 (0이면 자동)
%   centerCropRatio  : 중앙 크롭 비율 (0~1, 기본 1.0=전체)
% =========================================================================

    %% 기본값
    if nargin < 1, directory       = 'DataSet'; end
    if nargin < 2, objectNames     = {'circle','scratched_circle'}; end
    if nargin < 3, labels          = objectNames; end
    if nargin < 4, targetRows      = zeros(1, numel(objectNames)); end
    if nargin < 5 || centerCropRatio <= 0 || centerCropRatio > 1
        centerCropRatio = 1.0;
    end

    if ischar(objectNames), objectNames = {objectNames}; end
    if ischar(labels),      labels      = {labels};      end

    numObj   = numel(objectNames);
    colorMat = [0.20 0.40 0.80;
                0.85 0.20 0.20;
                0.10 0.65 0.30;
                0.80 0.50 0.10;
                0.60 0.20 0.70];
    colorMat = colorMat(1:min(numObj, size(colorMat,1)), :);

    fprintf('========================================\n');
    fprintf(' RunComparison_RelativeX: %d개 시편 비교\n', numObj);
    fprintf(' X축 방식: 물체 중심 기준 상대좌표 (중심=0)\n');
    if centerCropRatio < 1.0
        fprintf(' 중앙 크롭: %.0f%% 적용\n', centerCropRatio*100);
    end
    fprintf('========================================\n\n');

    %% 1. 각 시편 Stereo() 실행
    results = cell(numObj, 1);
    status  = strings(numObj, 1);

    for k = 1:numObj
        fprintf('\n[%d/%d] %s 처리 중...\n', k, numObj, objectNames{k});
        fprintf('----------------------------------------\n');
        try
            if targetRows(min(k,end)) == 0
                results{k} = Stereo(directory, objectNames{k}, 8, 8, 0, centerCropRatio);
            else
                results{k} = Stereo(directory, objectNames{k}, 8, 8, targetRows(min(k,end)), centerCropRatio);
            end
            status(k) = "OK";
        catch ME
            fprintf('[경고] %s 실패: %s\n', objectNames{k}, ME.message);
            results{k} = [];
            status(k)  = "FAILED";
        end
    end

    %% 저장 폴더
    timestamp = datestr(now, 'yyyymmdd_HHMMSS');
    if centerCropRatio < 1.0
        outDir = fullfile('results', sprintf('%s_relativeX_crop%02d', ...
                 timestamp, round(centerCropRatio*100)));
    else
        outDir = fullfile('results', sprintf('%s_relativeX', timestamp));
    end
    mkdir(outDir);
    fprintf('\n[비교 분석] 저장 폴더: %s\n', outDir);

    validIdx = find(~cellfun(@isempty, results));
    if isempty(validIdx)
        fprintf('[오류] 처리된 시편 없음.\n');
        return;
    end

    %% ── [핵심] 상대좌표 계산 ────────────────────────────────────────────
    % 각 시편의 validCols 중앙을 0으로 맞춘 상대좌표 생성
    % relCols: validCols의 상대좌표 버전
    % relHalfWidth: 각 시편의 유효 구간 절반 폭
    relHalfWidths = zeros(numel(validIdx), 1);
    for i = 1:numel(validIdx)
        k  = validIdx(i);
        vc = results{k}.validCols;
        vcCenter = (vc(1) + vc(end)) / 2;       % 유효 구간 중심 (절대좌표)
        results{k}.relCols      = vc - vcCenter; % 중심=0 상대좌표
        results{k}.vcCenter     = vcCenter;       % 중심 절대좌표 (참고용)
        relHalfWidths(i) = (vc(end) - vc(1)) / 2;

        fprintf('[상대좌표] %s: 중심=col %.0f, 범위 ±%.0f px\n', ...
                results{k}.objectName, vcCenter, relHalfWidths(i));
    end

    % 공통 상대 X축: 가장 넓은 시편 기준 + 여백 10px
    XPAD         = 10;
    commonHalf   = max(relHalfWidths) + XPAD;
    commonRelXLim = [-commonHalf, commonHalf];

    fprintf('\n[공통 상대 X축] -%d ~ +%d px (물체 중심 기준)\n\n', ...
            round(commonHalf), round(commonHalf));

    %% 2. Fig 20: 입력 이미지 + 분석 행 (절대좌표 유지 — 이미지는 상대좌표 불가)
    try
        fig20 = figure(20); clf;
        set(fig20, 'Name','20. Input Images Comparison','Color','w');
        for k = 1:numObj
            subplot(1, numObj, k);
            if isempty(results{k}), axis off; title(labels{k}); continue; end
            r   = results{k};
            img = imread(sprintf('%s/%s/%s.%d.bmp', ...
                         directory, r.objectName, r.objectName, 0));
            if size(img,3)==3, img=img(:,:,1); end
            imshow(img, []);
            hold on;
            line([1,r.ncols],[r.targetRow,r.targetRow],'Color','r','LineWidth',2);
            hold off;
            title(sprintf('%s\nrow=%d', labels{k}, r.targetRow), 'FontSize',10);
        end
        sgtitle('Input Image + 분석 Row 비교', 'FontSize',12);
        saveas(fig20, fullfile(outDir, 'Fig20_Input_Comparison.png'));
    catch ME
        fprintf('[경고] Fig20 실패: %s\n', ME.message);
    end

    %% 3. Fig 21: Normal 프로파일 — 상대 X축 적용
    try
        fig21 = figure(21); clf;
        set(fig21, 'Name','21. Normal Profile Grid [상대 X축]','Color','w');
        set(fig21, 'Position',[50 50 1400 300*numObj]);

        profileFields = {'profileNx','profileNy','profileNz'};
        colTitles     = {'Nx Profile','Ny Profile','Nz Profile'};
        yLabels       = {'Nx','Ny','Nz'};
        yLines        = {0, 0, 0.8};
        yLims         = {[-1.1,1.1], [-1.1,1.1], [0,1.1]};

        for k = 1:numObj
            for c = 1:3
                subplot(numObj, 3, (k-1)*3 + c);
                if isempty(results{k})
                    axis off;
                    if k==1, title(colTitles{c}); end
                    continue;
                end
                r    = results{k};

                % 유효 픽셀 구간의 데이터만 상대좌표로 플롯
                yVec = r.(profileFields{c});
                yValid = yVec(r.rowMask);   % 유효 픽셀 값만

                plot(r.relCols, yValid, ...
                     'Color', colorMat(min(k,size(colorMat,1)),:), ...
                     'LineWidth', 1.2);
                yline(yLines{c}, 'k--', 'LineWidth', 0.8);
                grid on;
                ylabel(sprintf('%s\n%s', labels{k}, yLabels{c}), 'FontSize', 9);
                xlabel('물체 중심 기준 거리 (px)');  % ← 축 레이블 변경
                xlim(commonRelXLim);   % ← 공통 상대 범위 적용
                ylim(yLims{c});
                xline(0, 'k:', 'LineWidth', 0.8);   % 중심선 표시
                if k == 1, title(colTitles{c}, 'FontSize', 11); end
                if c == 1
                    text(0.03, 0.88, sprintf('Ra_{Nx}=%.4f', r.Ra_Nx), ...
                         'Units','normalized','FontSize',8, ...
                         'Color',colorMat(min(k,size(colorMat,1)),:));
                end
            end
        end
        sgtitle(sprintf('Surface Normal Profile 비교 [상대 X축: ±%d px, 중심=물체 중앙]', ...
                round(commonHalf)), 'FontSize',13);
        saveas(fig21, fullfile(outDir, 'Fig21_Normal_Grid.png'));
    catch ME
        fprintf('[경고] Fig21 실패: %s\n', ME.message);
    end

    %% 4. Fig 22: Albedo — 상대 X축 적용
    try
        fig22 = figure(22); clf;
        set(fig22, 'Name','22. Albedo Grid [상대 X축]','Color','w');
        set(fig22, 'Position',[50 50 1000 300*numObj]);

        for k = 1:numObj
            subplot(numObj, 2, (k-1)*2 + 1);
            if isempty(results{k}), axis off; continue; end
            r    = results{k};
            vAlb = r.profileAlbedo(r.rowMask);

            plot(r.relCols, vAlb, ...
                 'Color', colorMat(min(k,size(colorMat,1)),:), 'LineWidth', 1.2);
            grid on;
            ylabel(labels{k}, 'FontSize', 10);
            xlabel('물체 중심 기준 거리 (px)');
            ylim([0, 1.1]);
            xlim(commonRelXLim);   % ← 공통 상대 범위 적용
            xline(0, 'k:', 'LineWidth', 0.8);
            if k == 1, title('Albedo Profile', 'FontSize',11); end
            text(0.03, 0.12, sprintf('mean=%.3f\nstd=%.3f', mean(vAlb), std(vAlb)), ...
                 'Units','normalized','FontSize',8,'Color',colorMat(min(k,size(colorMat,1)),:));

            subplot(numObj, 2, (k-1)*2 + 2);
            if ~isempty(vAlb)
                histogram(vAlb, 30, 'FaceColor', colorMat(min(k,size(colorMat,1)),:), ...
                          'FaceAlpha', 0.6, 'EdgeColor','none');
            end
            grid on;
            xlabel('Albedo'); ylabel('Pixel Count');
            xlim([0,1]);
            if k == 1, title('Albedo 분포 (균일할수록 고름)', 'FontSize',11); end
        end
        sgtitle('Albedo 비교 (행=시편)', 'FontSize',13);
        saveas(fig22, fullfile(outDir, 'Fig22_Albedo_Grid.png'));
    catch ME
        fprintf('[경고] Fig22 실패: %s\n', ME.message);
    end

    %% 5. Fig 23: Paper Figure — 상대 X축 적용
    SMOOTH_WINDOW = 40;
    try
        fig23 = figure(23); clf;
        set(fig23, 'Name','23. Paper Figure [상대 X축]','Color','w');
        set(fig23, 'Position',[50 50 1400 350*numObj]);

        albSmooth = cell(numObj, 1);
        devSmooth = cell(numObj, 1);

        for k = validIdx(:)'
            r    = results{k};
            vNx  = r.profileNx(r.rowMask);
            vAlb = r.profileAlbedo(r.rowMask);
            if ~isempty(vNx)
                devSmooth{k} = movmean(abs(vNx - mean(vNx)), SMOOTH_WINDOW);
            end
            if ~isempty(vAlb)
                albSmooth{k} = movmean(vAlb, SMOOTH_WINDOW);
            end
        end

        for k = 1:numObj
            color_k = colorMat(min(k, size(colorMat,1)), :);
            r = results{k};

            % 열 1: 입력 이미지 (절대좌표 유지)
            subplot(numObj, 3, (k-1)*3 + 1);
            if ~isempty(r)
                try
                    img = imread(sprintf('%s/%s/%s.%d.bmp', ...
                                 directory, r.objectName, r.objectName, 0));
                    if size(img,3)==3, img=img(:,:,1); end
                    imshow(img, []);
                    hold on;
                    line([1,size(img,2)],[r.targetRow,r.targetRow], ...
                         'Color','r','LineWidth',2);
                    hold off;
                catch, axis off;
                end
            else
                axis off;
            end
            ylabel(labels{k}, 'FontSize',12, 'FontWeight','bold');
            if k == 1, title('Input', 'FontSize',11); end

            % 열 2: Albedo — 상대 X축
            subplot(numObj, 3, (k-1)*3 + 2);
            if ~isempty(r) && ~isempty(albSmooth{k})
                vAlb = r.profileAlbedo(r.rowMask);
                hold on;
                plot(r.relCols, albSmooth{k}, 'Color',color_k, 'LineWidth',2.2);
                alb_mean = mean(vAlb);
                yline(alb_mean, '--', sprintf('mean=%.3f', alb_mean), ...
                      'Color',color_k, 'LineWidth',1.2, 'FontSize',9, ...
                      'LabelHorizontalAlignment','left');
                xline(0, 'k:', 'LineWidth', 0.8);
                hold off;
                grid on;
                xlabel('물체 중심 기준 거리 (px)'); ylabel('Albedo');
                ylim([0, 1.1]);
                xlim(commonRelXLim);   % ← 공통 상대 범위 적용
                title(sprintf('Albedo  std=%.3f', std(vAlb)), 'FontSize',10);
            else
                axis off;
            end
            if k == 1
                title(sprintf('Albedo Profile (window=%d) [상대 X축]', SMOOTH_WINDOW), 'FontSize',10);
            end

            % 열 3: Deviation — 상대 X축
            subplot(numObj, 3, (k-1)*3 + 3);
            if ~isempty(r) && ~isempty(devSmooth{k})
                hold on;
                plot(r.relCols, devSmooth{k}, 'Color',color_k, 'LineWidth',2.2);
                yline(r.Ra_dev_Nx, '--', ...
                      sprintf('Ra_{dev}=%.4f', r.Ra_dev_Nx), ...
                      'Color',color_k, 'LineWidth',1.5, 'FontSize',9, ...
                      'LabelHorizontalAlignment','right');
                xline(0, 'k:', 'LineWidth', 0.8);
                hold off;
                grid on;
                xlabel('물체 중심 기준 거리 (px)'); ylabel('|Nx - mean(Nx)|');
                xlim(commonRelXLim);   % ← 공통 상대 범위 적용
                title(sprintf('Deviation  Ra_{dev}=%.4f', r.Ra_dev_Nx), 'FontSize',10);
            else
                axis off;
            end
            if k == 1
                title(sprintf('Deviation Profile (Group B, w=%d) [상대 X축]', ...
                      SMOOTH_WINDOW), 'FontSize',10);
            end
        end

        sgtitle(sprintf('Paper Figure [상대 X축: ±%d px, 중심=물체 중앙]', round(commonHalf)), ...
                'FontSize',13, 'FontWeight','bold');
        saveas(fig23, fullfile(outDir, 'Fig23_Paper_Smoothed.png'));
    catch ME
        fprintf('[경고] Fig23 실패: %s\n', ME.message);
    end

    %% 6. Fig 24: Ra Bar chart (X축 방식 무관, 동일)
    try
        fig24 = figure(24); clf;
        set(fig24, 'Name','24. Ra Bar Chart Comparison','Color','w');

        metricFields = {'Ra_Nx','Ra_albedo_hf','Ra_dev_Nx','Ra_dev_Ny', ...
                        'Ra_dev_combined','Ra_dev_albedo','Ra_Nx_nz','Ra_dev_Nx_nz'};
        dispNames    = {'Ra_{Nx}[A]','Ra_{alb,hf}[A]','Ra_{dev,Nx}[B]','Ra_{dev,Ny}[B]', ...
                        'Ra_{dev,comb}[B]','Ra_{dev,alb}[B]','Ra_{Nx,nz}[C]','Ra_{dev,nz}[C]'};

        vals = NaN(numObj, numel(metricFields));
        for k = 1:numObj
            if isempty(results{k}), continue; end
            for m = 1:numel(metricFields)
                if isfield(results{k}, metricFields{m})
                    vals(k,m) = results{k}.(metricFields{m});
                end
            end
        end

        numMetrics = numel(metricFields);
        for m = 1:numMetrics
            subplot(2, ceil(numMetrics/2), m);
            b = bar(vals(:,m), 'FaceColor','flat');
            for k = 1:numObj
                b.CData(k,:) = colorMat(min(k,size(colorMat,1)),:);
            end
            xticks(1:numObj); xticklabels(labels); xtickangle(20);
            title(dispNames{m}, 'Interpreter','tex', 'FontSize',9);
            grid on;
        end
        sgtitle('Ra 지표 비교 (Bar Chart) — [B] 그룹이 스크래치 감지 핵심', 'FontSize',11);
        saveas(fig24, fullfile(outDir, 'Fig24_Ra_Bar_Comparison.png'));
    catch ME
        fprintf('[경고] Fig24 실패: %s\n', ME.message);
    end

    %% 7. CSV 저장
    try
        fid = fopen(fullfile(outDir, 'surface_metrics_comparison.csv'), 'w');
        fprintf(fid, 'Object,Row,vcCenter,');
        fprintf(fid, 'Ra_Nx[A],Ra_Ny[A],Ra_angle[A],Ra_albedo_hf[A],');
        fprintf(fid, 'Ra_dev_Nx[B],Ra_dev_Ny[B],Ra_dev_combined[B],Ra_dev_albedo[B],');
        fprintf(fid, 'Ra_Nx_nz[C],Ra_dev_Nx_nz[C],Ra_dev_alb_nz[C],');
        fprintf(fid, 'Ra_lowfreq[D],Ra_highfreq[D]\n');
        for k = 1:numObj
            if isempty(results{k})
                fprintf(fid, '%s,FAILED\n', objectNames{k}); continue;
            end
            r = results{k};
            fprintf(fid, '%s,%d,%.0f,', r.objectName, r.targetRow, r.vcCenter);
            fprintf(fid, '%.6f,%.6f,%.4f,%.6f,', r.Ra_Nx, r.Ra_Ny, r.Ra_angle, r.Ra_albedo_hf);
            fprintf(fid, '%.6f,%.6f,%.6f,%.6f,', r.Ra_dev_Nx, r.Ra_dev_Ny, r.Ra_dev_combined, r.Ra_dev_albedo);
            fprintf(fid, '%.6f,%.6f,%.6f,', r.Ra_Nx_nz, r.Ra_dev_Nx_nz, r.Ra_dev_alb_nz);
            fprintf(fid, '%.6f,%.6f\n', r.Ra_lowfreq, r.Ra_highfreq);
        end
        fclose(fid);
        fprintf('   CSV 저장 완료\n');
    catch ME
        fprintf('[경고] CSV 저장 실패: %s\n', ME.message);
    end

    fprintf('\n>> RunComparison_RelativeX 완료! → %s\n', outDir);
    fprintf('========================================\n');
end