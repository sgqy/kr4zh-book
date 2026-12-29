\NeedsTeXFormat{LaTeX2e}
\ProvidesClass{krbook}[2026/12/27 《韩语DLC》版式]
% SPDX-License-Identifier: MIT
% 开本 JIS B5，双面排，边栏总在外侧。
% 两种输出：screen 屏幕彩色（默认）、print 印刷彩色（CMYK，四边带出血）。
% 一课一个文件，只写正文，第一行是 \lesson{课号}；整册是 vol1/book.tex 这样的文件。
\newcommand\krversion{1.0} % 印在版权页上，发布新版本时改
\newif\ifkr@print
\def\kr@out{screen}
\DeclareOption{screen}{\def\kr@out{screen}\kr@printfalse}
\DeclareOption{print}{\def\kr@out{print}\kr@printtrue}
\ProcessOptions\relax
\LoadClass[10pt,twoside]{article}
\RequirePackage[paperwidth=182mm,paperheight=257mm,inner=20mm,textwidth=108mm,top=22mm,textheight=212mm,headheight=12pt,headsep=6mm,footskip=9mm,nomarginpar]{geometry}
\RequirePackage[no-math]{luatexja-fontspec}
\RequirePackage{xcolor,array,multicol,luamplib}
% 插图里没写颜色的线和字，宏包默认用 RGB 的黑，印刷时会变成四色黑。改成灰度，只用黑墨
\everymplib{defaultcolormodel := 3; numeric black, white, background; black := 0; white := background := 1;}
\newdimen\fullw\fullw=145mm        % 通栏宽：正文栏 + 间隔 + 边栏
\newdimen\krmarginsep\krmarginsep=5mm
\newdimen\krmarginw\krmarginw=32mm
\directlua{krbook = require("krbook")}
\edef\kr@markattr{\directlua{tex.print(krbook.markattr)}}
\edef\kr@fullattr{\directlua{tex.print(krbook.fullattr)}}
\edef\kr@headattr{\directlua{tex.print(krbook.headattr)}}
\directlua{krbook.setup_colors("\kr@out")}
% 前言、索引等没有边栏的页面，正文放宽到通栏；\kr@width 只能在新的一页开头用
\newcommand\kr@width[1]{\global\textwidth#1\relax\global\hsize\textwidth\global\columnwidth\textwidth\global\linewidth\textwidth
  \global\evensidemargin\dimexpr\paperwidth-20mm-\textwidth-1in\relax}
% 出血：印刷版四边各多 3 mm，裁掉以后和屏幕版一样大，版面的位置不变。三册和附册都用这里的数，画出来的样子见 appendix/bleed.tex
\newdimen\krbleed\krbleed=3mm
\newdimen\krsafe\krsafe=5mm % 安全距离：字和图离裁切线至少这么远
\ifkr@print\AddToHook{begindocument/end}{% geometry 到 begindocument 才定页面大小，要排在它后面
  \pagewidth\dimexpr\paperwidth+2\krbleed\relax \pageheight\dimexpr\paperheight+2\krbleed\relax
  \pdfvariable horigin\dimexpr1in+\krbleed\relax \pdfvariable vorigin\dimexpr1in+\krbleed\relax
  \directlua{local page, trim = krbook.boxes() pdf.setpageattributes("/BleedBox[" .. page .. "]/TrimBox[" .. trim .. "]")}}\fi

% ---------- 字体 ----------
% 每多一种字号就要多载入一批字体，全书只用 8、9.3、10、10.5、11.5、13、17、23 pt
\directlua{luaotfload.add_fallback("krserif",{"name:NotoSerifCJKkr-Regular:mode=node;script=hang;"})
  luaotfload.add_fallback("krsans",{"name:NotoSansCJKkr-Medium:mode=node;script=hang;"})}
\setmainfont{CharisSIL}[Extension=.ttf,UprightFont=*-Regular,BoldFont=*-Bold,ItalicFont=*-Italic,UprightFeatures={RawFeature={fallback=krserif}},BoldFeatures={RawFeature={fallback=krsans}}]
\setmainjfont{Noto Serif CJK SC}[JFM=quanjiao,BoldFont={Noto Sans CJK SC Medium},BoldFeatures={JFM=quanjiao}]
\setsansjfont{Noto Sans CJK SC}[JFM=quanjiao,BoldFont={Noto Sans CJK SC Bold},BoldFeatures={JFM=quanjiao}]
\setsansfont{Noto Sans CJK SC}[BoldFont={Noto Sans CJK SC Bold}]
\setmonofont{Noto Sans Mono CJK SC}
\newjfontfamily\jafont{Noto Serif CJK JP}[JFM=ujis,BoldFont={Noto Sans CJK JP Medium},BoldFeatures={JFM=ujis}]
\newjfontfamily\hanjafont{Noto Serif CJK KR}[JFM=ujis]
\newfontfamily\kofont{Noto Serif CJK KR}[Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6},BoldFont={Noto Sans CJK KR Medium},BoldFeatures={Script=Hangul,Language=Korean}]
\newfontfamily\kosans{Noto Sans CJK KR}[Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6},BoldFont={Noto Sans CJK KR Bold},BoldFeatures={Script=Hangul,Language=Korean}]
% 古谚文要用 HarfBuzz 排，不然旁点跑到字的右边，ㆁ、ㆆ 收音会拆开
\newfontfamily\koold{Noto Serif CJK KR}[Renderer=HarfBuzz,Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6}]
\ltjsetparameter{jacharrange={-2,-7},xkanjiskip={.2\zw plus 1pt minus .5pt}}
% “1～5”不在波浪线两边换行，日语的“〜から”不在波浪线后面换行
\ltjsetparameter{prebreakpenalty={`～,10000},postbreakpenalty={`～,10000}}
\ltjsetparameter{postbreakpenalty={`〜,10000}}
% 韩文按西文断行；进入页眉、边栏前要用 \zhsetup 复位，否则会继承韩文设置而缺字
\newcommand\zhsetup{\normalfont\ltjsetparameter{jacharrange={-2,+3,+6,-7,+9}}}
\newcommand\kosetup{\kofont\ltjsetparameter{jacharrange={-3,-6,-7,-9}}}
\newcommand\ko[1]{{\kosetup #1}}
\newcommand\kohead[1]{{\kosetup\kosans\bfseries #1}}
\newcommand\ja[1]{{\jafont #1}}
\newcommand\ipa[1]{{\normalfont\ltjsetparameter{jacharrange={-2,-3,-9}}[#1]}}
\newcommand\krlen{{\normalfont\ltjsetparameter{jacharrange={-2,-3,-9}}\symbol{"02D0}}}  % 长音符号 ː，写在谚文读音里；韩文字体没有这个字
\newcommand\ipaof[1]{\ipa{\directlua{tex.sprint(-2,krbook.ipa("\luaescapestring{#1}"))}}}

% ---------- 韩文标记 ----------
% \K{저<는> {대학교|大學校}<에서> [같이=가치] 가<<아서>>}
\protected\def\K#1{{\kosetup\directlua{krbook.K("\luaescapestring{\detokenize{#1}}")}}}
\font\krrubylarge="name:NotoSansCJKkr-Regular:mode=node;script=hang;language=kor;" at 6.7pt
\font\krrubysmall="name:NotoSansCJKkr-Regular:mode=node;script=hang;language=kor;" at 6pt
\newcommand\krcell[2]{\leavevmode\begingroup
  \setbox0\hbox{#1}\setbox2\hbox{{\ifdim\f@size pt>11pt \krrubylarge\else\krrubysmall\fi\color{krhanja}#2}}%
  \hbox to\wd0{\rlap{\raise1.02em\hbox to\wd0{\hss\box2\hss}}\box0}\endgroup}
\newcommand\krgram[1]{\begingroup\directlua{if krbook.level >= 3 then tex.sprint("\\color{krgram}") end}#1\endgroup}
\newcommand\krtarget[1]{\begingroup\directlua{if krbook.level >= 1 then tex.sprint("\\color{krgram}") krbook.newmark("target") end}#1\endgroup}
\newcommand\krsound[3]{\begingroup\directlua{if krbook.level >= 2 then krbook.newmark("sound") end}#1\endgroup
  \directlua{krbook.soundnote("\luaescapestring{\detokenize{#2}}","\luaescapestring{\detokenize{#3}}")}}
\newcommand\krsample[2]{\begingroup\directlua{krbook.newmark("#1")}\ifcsname krsample@#1\endcsname\else\color{krgram}\fi\ko{#2}\endgroup} % 凡例里的样子：gram、target、sound
\expandafter\let\csname krsample@sound\endcsname\relax
\newcommand\krpron[1]{{\color{krsound}\ko{\,[#1]}}}
\newcommand\krword[1]{\ko{#1}}
\newcommand\krhan[1]{{\color{krhanja}\ko{#1}}}
\newdimen\kr@saywd \kr@saywd=33.6pt % 说话人名字占的宽度
% 韩文正文。hanja: all/first/hard/none，不写就按课号自动定；size/lead 是字号和行距
\ExplSyntaxOn
\keys_define:nn{krbook/text}{
  size.tl_set:N=\l_kr_size_tl, lead.tl_set:N=\l_kr_lead_tl, hanja.tl_set:N=\l_kr_hanja_tl,
  save.tl_set:N=\l_kr_save_tl, save.initial:n={},
  small.meta:n={size=10.5,lead=20}, % 泛读和例题用，比精读小一号
  size.initial:n=11.5, lead.initial:n=24, hanja.initial:n={} }
\NewDocumentEnvironment{krtext}{O{}+b}{
  \par\begingroup\keys_set:nn{krbook/text}{#1}
  \directlua{krbook.saved=krbook.hanja~krbook.hanja=("\l_kr_hanja_tl"):match("\@percentchar a+")~or~krbook.hanja~
    krbook.texts["\l_kr_save_tl"]="\luaescapestring{\detokenize{#2}}"}
  \kosetup\fontsize{\l_kr_size_tl pt}{\l_kr_lead_tl pt}\selectfont
  \parindent1em\rightskip0pt plus5em\relax\clubpenalty0\relax % 行距大，段首一行可以留在页尾，免得空出两三行
  \kr@saywd=\directlua{tex.sprint(krbook.saywidth("\luaescapestring{\detokenize{#2}}"))}em\relax
  \directlua{krbook.K("\luaescapestring{\detokenize{#2}}")}\par
  \directlua{krbook.hanja=krbook.saved}\endgroup}{}
% 诗的分节：两节之间多空一点。页尾放不下两行，就从下一页开始，不把一节拆开
\newcommand\krstanza{\par\addvspace{2.4mm}\penalty\z@\ifdim\dimexpr\pagegoal-\pagetotal<2\baselineskip \kr@endpage\fi}
% 课末重读：把前面用 save=名字 存下的课文再排一遍，只留谚文
\NewDocumentCommand\kragain{O{}m}{
  \par\begingroup\keys_set:nn{krbook/text}{size=10.5,lead=19,#1}
  \kosetup\fontsize{\l_kr_size_tl pt}{\l_kr_lead_tl pt}\selectfont
  \parindent1em\rightskip0pt plus5em\relax
  \kr@saywd=\directlua{tex.sprint(krbook.saywidth(krbook.texts["#2"]))}em\relax
  \directlua{krbook.again("#2")}\par\endgroup}
\ExplSyntaxOff
% 对话：说话人的名字悬在左边，写在每段开头。同一篇里有四个字的名字，整篇都多让一点
\newbox\kr@saybox
\newcommand\say[1]{\hangindent\kr@saywd\hangafter1\noindent\sbox\kr@saybox{\fontsize{9.3pt}{12pt}\selectfont\kosans\bfseries\color{krslate}#1}%
  \ifdim\wd\kr@saybox>\kr@saywd\ClassError{krbook}{说话人的名字太长：\detokenize{#1}}{最多四个字，不然会压到对话上。}\fi
  \hbox to\kr@saywd{\unhbox\kr@saybox\hfil}\ignorespaces}
% 汉字、日语音读、韩语读音，三样不拆行
\newcommand\kry[3]{\mbox{\krhan{#1} \ja{#2} \ko{#3}}}
\newcommand\kryomi[3]{\kry{#1}{#2}{#3}\hskip1.1em plus.4em minus.2em\penalty0 }
% 音高线：\pitch{가구}{LH}，L 低、H 高，一个音节一个字母
\newcommand\pitch[2]{\leavevmode\begingroup\setbox0\hbox{\ko{#1}}\hbox{\directlua{krbook.pitch("#2",\number\wd0,\number\ht0)}\box0}\endgroup}

% ---------- 边栏 ----------
\newbox\kr@notebox
\newcommand\kr@noattr{\attribute\kr@markattr-"7FFFFFFF\relax\attribute\kr@headattr-"7FFFFFFF\relax\attribute\kr@fullattr-"7FFFFFFF\relax}
\newcommand\side[1]{\begingroup
  \setbox\kr@notebox\vtop{\hsize\krmarginw\linewidth\hsize\columnwidth\hsize\zhsetup\fontsize{8pt}{12.5pt}\selectfont
    \kr@noattr\color@begingroup\normalcolor\parindent0pt\raggedright\hangindent1em\hangafter1\leavevmode #1\par\color@endgroup}%
  \directlua{if not krbook.dry then krbook.note(\number\kr@notebox) end}\endgroup}
% 生词：一行放得下就全写在一行，放不下就把“中文｜日语”另起一行。两种写法相同的只写一次
\newcommand\krglossline[3]{\def\kr@zh{#2}\def\kr@jp{#3}\ifx\kr@zh\kr@jp\let\kr@jp\@empty\fi
  \setbox0\hbox{#1\hskip.5em #2\ifx\kr@jp\@empty\else\krbar\ja{#3}\fi}\setbox2\hbox{#1}%
  \ifdim\wd0>\hsize \ifdim\wd2>\hsize\unhbox2\else\box2\fi\hfil\break\hbox{#2}\ifx\kr@jp\@empty\else\krbar\ja{#3}\fi\else\unhbox0 \fi}
\newcommand\krbar{｜}
\newcommand\g[1]{\side{\directlua{krbook.gloss("\luaescapestring{#1}")}}} % 生词，内容取自词库
\newcommand\gphrase[3]{\side{\krglossline{\ko{#1}}{#2}{#3}}} % 词组：韩文、中文、日语
\newcommand\gform[2]{\side{\setbox0\hbox{{\color{krgram}\ko{#1}}}\setbox2\hbox{\ja{#2}}% 语法形式，只给日语对应
  \copy0 \ifdim\dimexpr\wd0+\wd2+.5em>\hsize\hfil\break\else\hskip.5em\fi\unhbox2 }}
\newcommand\sidenote[2]{\side{\textbf{#1}\par\hangindent0pt\hangafter1\relax #2}}
\newcommand\sidewarn[2]{\side{\fboxsep1.4mm\hangindent0pt\hskip0pt\colorbox{krwarnbg}{\parbox[t]{\dimexpr\krmarginw-2.8mm}{\raggedright\textbf{#1}\par #2}}}}

% ---------- 通栏 ----------
% full 是不跨页的盒子；wide 是可跨页的通栏正文
\newenvironment{full}{\par\hbox attr\kr@fullattr=1 to\hsize\bgroup\begin{minipage}{\fullw}\parindent0pt}{\end{minipage}\hss\egroup}
\newenvironment{wide}{\par\attribute\kr@fullattr=1 \hsize\fullw\linewidth\fullw\columnwidth\fullw}{\par}

% ---------- 册、部、课 ----------
% 标题、学完能做、汉字线等都取自 data/units.tsv，课文文件里只写课号
\newif\ifkr@book      % 正在编整册
\newif\ifkr@afterpart % 刚排完分部标题，下一课接在同一页
\newif\ifkr@inunit    % 前面是写好的课或测试，后面的卡片要另起一页
\newcommand\kr@hunit{} \newcommand\kr@hpart{} \newcommand\kr@hbook{韩语DLC}
\newcommand\krvolume[1]{\directlua{krbook.set_volume(#1)}} % 0 是附册；定义 \krvol 册号、\krvolname 册名、\krvoltopic 内容、\krvollevel 程度
\newcommand\kr@endpage{\directlua{krbook.chapter_end=true}\clearpage\directlua{krbook.chapter_end=false}}
\newcommand\kr@recto{\kr@endpage\ifodd\c@page\else\directlua{krbook.chapter_end=true}\thispagestyle{empty}\null\clearpage\directlua{krbook.chapter_end=false}\fi}
\newcommand\kr@dest[1]{\pdfextension dest name{#1} xyz\relax}
\newcommand\kr@outline[3]{\pdfextension outline goto name{#1} count #2{\directlua{tex.sprint(-2,krbook.utf16("\luaescapestring{#3}"))}}\relax}
\newcommand\kr@openunit{\ifkr@afterpart\global\kr@afterpartfalse\vspace{4mm}\else\kr@endpage\fi\global\kr@inunittrue\directlua{krbook.cards=false}}
\newcommand\kr@opencard{\par\ifkr@inunit\kr@endpage\global\kr@inunitfalse\else\ifkr@afterpart\vspace{5mm}\else\addvspace{7mm plus3mm minus2mm}\fi\fi\global\kr@afterpartfalse\directlua{krbook.cards=true}}
\newcommand\kr@band[5]{% 课号、标题、副标题、第一行、第二行
  \begin{full}\fboxsep0pt
    \colorbox{krslatebg}{\begin{minipage}{\fullw}\kern3.2mm\hskip4mm
      \begin{minipage}[t]{15mm}\sffamily\bfseries\fontsize{23pt}{23pt}\selectfont\color{krslate}#1\end{minipage}%
      \begin{minipage}[t]{120mm}{\sffamily\bfseries\fontsize{17pt}{23pt}\selectfont #2}\hskip4mm{\fontsize{10pt}{14pt}\selectfont #3}\\[1.2mm]
        \fontsize{9.3pt}{14pt}\selectfont #4\par #5\end{minipage}\par\kern3.2mm\end{minipage}}%
  \end{full}\par\nobreak\vspace{3mm}}
\newcommand\lesson[1]{\ifkr@book\else\directlua{krbook.lone("#1")}\fi\kr@openunit
  \directlua{krbook.open_unit("#1") krbook.watch()}\setcounter{krq}{0}%
  \kr@dest{kru#1}\kr@outline{kru#1}{0}{\kr@uplain}%
  \gdef\kr@hunit{\kr@hnumber\quad\kr@utitle}\addcontentsline{toc}{krunit}{#1}%
  \kr@band{#1}{\kr@utitle}{\kr@usub}{\textbf{学完能做}\enspace\kr@ugoal}{\ifx\kr@upre\@empty\else\textbf{要先会}\enspace\kr@upre\fi}}
% 分部标题：另起一页，后面直接排第一课。前面是计划卡片、这一页还空着一大半，就接着排
% 第二、三册很厚，要在两部分之间分成上下两本装订，所以第二部分从右页开始
\newcommand\krpart[1]{\par
  \ifnum\krvol>1 \ifnum#1>1 \kr@recto\fi\fi
  \ifkr@inunit\kr@endpage\else\ifdim\pagetotal>0pt \ifdim\dimexpr\pagegoal-\pagetotal<100mm \kr@endpage\else\addvspace{12mm}\fi\fi\fi
  \global\kr@inunitfalse\directlua{krbook.open_part("#1")}%
  \kr@dest{krp#1}\kr@outline{krp#1}{\kr@pcount}{\kr@pname\space\kr@ptitle}%
  \gdef\kr@hpart{\kr@pname\quad\kr@ptitle}\gdef\kr@hunit{\kr@prange}\addcontentsline{toc}{krpart}{#1}%
  \begin{full}\fboxsep0pt\colorbox{krslate}{\hbox to\fullw{\vrule width0pt height8.6mm depth4.4mm\hskip4mm\color{white}\sffamily
    {\fontsize{10pt}{14pt}\selectfont\kr@pname}\hskip4mm{\bfseries\fontsize{17pt}{23pt}\selectfont\kr@ptitle}\hfil{\fontsize{10pt}{14pt}\selectfont\kr@prange}\hskip4mm}}\par
    \vspace{2.6mm}\parindent2em\kr@pintro\par\end{full}\par\global\kr@afterparttrue}
% 还没写的课：一张计划卡片，几课排在一页，页眉上注明
\newcommand\krcard[1]{\kr@opencard
  \directlua{krbook.open_unit("#1")}\kr@dest{kru#1}\kr@outline{kru#1}{0}{\kr@uplain}%
  \gdef\kr@hunit{还没写的课}\addcontentsline{toc}{krunit}{#1}%
  \kr@cardhead{#1}{\kr@utitle}{\kr@usub}\begin{wide}\directlua{krbook.card("#1")}\end{wide}}
\newcommand\krtestcard[1]{\kr@opencard
  \directlua{krbook.open_test("#1")}\kr@dest{krt#1}\kr@outline{krt#1}{0}{\kr@uplain}%
  \gdef\kr@hunit{还没写的课}\addcontentsline{toc}{krtest}{#1}%
  \kr@cardhead{测}{\kr@utitle}{\kr@usub}\begin{wide}\directlua{krbook.testcard("#1")}\end{wide}}
\newcommand\kr@cardhead[3]{%
  \begingroup\attribute\kr@headattr=1 \hbox attr\kr@fullattr=1 to\hsize{\fboxsep0pt\colorbox{krslatebg}{\hbox to\fullw{\vrule width0pt height6.2mm depth2.6mm\hskip3mm
    \hbox to14mm{\sffamily\bfseries\fontsize{13pt}{13pt}\selectfont\color{krslate}#1\hss}%
    {\sffamily\bfseries\fontsize{13pt}{17pt}\selectfont #2}\hskip4mm{\fontsize{9.3pt}{14pt}\selectfont #3}\hfil}}\hss}\endgroup\nobreak\vspace{1.4mm}}
\newcommand\krrow[2]{\par{\hangindent17mm\hangafter1\noindent\fontsize{9.3pt}{15.6pt}\selectfont\makebox[17mm][l]{\sffamily\bfseries #1}\rightskip0pt plus1fil\relax#2\par}}
% 卡片里的语法：形式和日语尽量不拆开
\newcommand\krform[2]{\setbox0\hbox{{\color{krgram}\ko{#1}}\hskip.45em\ja{#2}}\ifdim\wd0>\dimexpr\hsize-17mm{\color{krgram}\ko{#1}}\hskip.45em\ja{#2}\else\box0 \fi}
\newcommand\krformsep{\hskip1.3em plus.8em minus.3em\relax}
% 阶段测试和模拟考试：答案写在 krtestkey 里，排在附册。第一册第 30 课是模拟考试，也用 krtestkey
\newcommand\krtest[1]{\kr@openunit
  \directlua{krbook.open_test("#1") krbook.watch()}\setcounter{krq}{0}%
  \kr@dest{krt#1}\kr@outline{krt#1}{0}{\kr@uplain}%
  \gdef\kr@hunit{\kr@utitle}\addcontentsline{toc}{krtest}{#1}%
  \kr@band{测}{\kr@utitle}{\kr@usub}{\textbf{题量}\enspace\kr@ugoal}{\textbf{过关}\enspace\kr@upre\hskip1.6em\textbf{没过关}\enspace\kr@ufail\hskip1.6em\textbf{答案}\enspace 在附册}}
% \sect[颜色]{标题}：hanja 汉字、gram 语法、sound 发音，其余用 slate
\newcommand\sect[2][slate]{\par\addvspace{4.6mm plus1.2mm minus.6mm}%
  {\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{13pt}{18pt}\selectfont\color{kr#1}#2\par}\nobreak\vspace{.8mm}}
\newcommand\subsect[1]{\par\addvspace{2.6mm plus.6mm minus.4mm}{\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{10pt}{15pt}\selectfont #1\par}\nobreak\vspace{.4mm}}
% 语法条目：形式、日语对应
\newcommand\grammar[2]{\par\addvspace{3mm plus1mm minus.6mm}%
  {\attribute\kr@headattr=1 \noindent\fboxsep1.4mm\colorbox{krgrambg}{\hbox to\dimexpr\hsize-2.8mm{{\color{krgram}\kosetup\kosans\bfseries\fontsize{13pt}{17pt}\selectfont\directlua{krbook.form("\luaescapestring{\detokenize{#1}}")}}\hskip5mm{\fontsize{10pt}{17pt}\selectfont\ja{#2}}\hfil}}\par}\nobreak\vspace{1.4mm}}
\newcommand\trap[1]{\par\addvspace{2mm}\noindent{\fboxsep2mm\colorbox{krwarnbg}{\parbox{\dimexpr\hsize-4mm}{\fontsize{9.3pt}{15.6pt}\selectfont\textbf{陷阱}\enspace #1}}}\par\addvspace{2mm}}

% ---------- 表格 ----------
% 列型用 L、C、R，单元格不会自动折行；放得进正文栏就用正文栏，放不下用通栏，再放不下就报错
% \begin{krtab}[color=gram,split]{LLL}{表头 & 表头 & 表头} 内容 \end{krtab}
% 词表的行：\vocab[列名][并排数]{课}{分组}
\NewDocumentCommand\vocab{O{谚文,汉字,发音,日语,中文,提示}O{1}mm}{\directlua{krbook.vocab("#3","#4","#1",#2)}}
\newcommand\kr@cf{}
\newcolumntype{L}{>{\kr@cf}l}\newcolumntype{C}{>{\kr@cf}c}\newcolumntype{R}{>{\kr@cf}r}
\newbox\kr@tab
\newdimen\kr@target
\newdimen\kr@maxsep\kr@maxsep=5mm % 列与列最多隔这么远的两倍，再宽就看不出哪几格是一行
\newcount\kr@cols
% 表头靠底色分开，表里不画线，只在最后画一条。小标题上面多空一点
\newcommand\krgroup[1]{\noalign{\gdef\kr@cf{}}\multicolumn{\kr@cols}{@{\hskip1.6mm}l}{\vrule width0pt height15.5pt\attribute\kr@headattr=1 \sffamily\bfseries #1}\\}
\newcommand\cellstack[1]{\begin{tabular}[c]{@{}l@{}}#1\end{tabular}}
\ExplSyntaxOn
\tl_new:N\l_kr_tcolor_tl \tl_new:N\l_kr_tsize_tl \tl_new:N\l_kr_tlead_tl
\bool_new:N\l_kr_split_bool
\keys_define:nn{krbook/tab}{
  color.tl_set:N=\l_kr_tcolor_tl, size.tl_set:N=\l_kr_tsize_tl, lead.tl_set:N=\l_kr_tlead_tl,
  split.bool_set:N=\l_kr_split_bool, split.default:n=true,
  color.initial:n=slate, size.initial:n=9.3, lead.initial:n=15.6 }
\cs_new_protected:Npn\kr_build_table:nnn #1#2#3{
  \setbox\kr@tab\hbox{\fontsize{\l_kr_tsize_tl pt}{\l_kr_tlead_tl pt}\selectfont
    \gdef\kr@cf{\sffamily\bfseries}
    \begin{tabular}{@{\hskip1.6mm}#1@{\hskip1.6mm}}#2\\\noalign{\gdef\kr@cf{}}#3\noalign{{\color{krslate}\hrule~height.4pt\kr@rule}}\end{tabular}}
  \directlua{krbook.tablehead(\number\kr@tab,"\l_kr_tcolor_tl bg")}}
\NewDocumentEnvironment{krtab}{O{}mm+b}{
  \par\addvspace{2.6mm}\begingroup\keys_set:nn{krbook/tab}{#1}
  \tabcolsep1.5mm\kr@cols=\tl_count:n{#2}\relax\let\kr@rule\@empty
  \directlua{krbook.dry=true}\kr_build_table:nnn{#2}{#3}{#4}\directlua{krbook.dry=false}
  \ifdim\wd\kr@tab>\fullw
    \ClassError{krbook}{表格太宽：\the\wd\kr@tab，通栏只有 \the\fullw}{减列或缩短文字，不要让单元格折行。}
  \fi
  \ifdim\wd\kr@tab>\hsize\kr@target\fullw\else\kr@target\hsize\fi
  \ifnum\kr@cols>1 \advance\tabcolsep\dimexpr(\kr@target-\wd\kr@tab)/(2*\kr@cols-2)\relax\ifdim\tabcolsep>\kr@maxsep\tabcolsep\kr@maxsep\fi\fi
  \def\kr@rule{width\kr@target}
  \kr_build_table:nnn{#2}{#3}{#4}
  \ifdim\kr@target>\hsize\def\kr@tattr{1}\else\def\kr@tattr{0}\fi
  \bool_if:NTF\l_kr_split_bool
    {\nobreak\directlua{krbook.splittable(\number\kr@tab,\kr@tattr)}}
    {\hbox attr\kr@fullattr=\kr@tattr~to\hsize{\box\kr@tab\hss}}
  \endgroup\par\addvspace{2.2mm}}{}
\ExplSyntaxOff

% ---------- 例句 ----------
% \ex{韩文}{日文}、\exok、\exno：日文排在韩文下面，两行挨紧，和上下文拉开。左边和段首的字对齐
\newcommand\kr@ex[5]{\par\addvspace{1.3mm}{\parindent0pt\leftskip2em\rightskip0pt plus5em\relax
  \fontsize{10.5pt}{18pt}\selectfont\leavevmode\llap{\hbox to4.8mm{#1\hss}}\K{#2}\par\nobreak
  \fontsize{9.3pt}{14.5pt}\selectfont\noindent\ja{#3}#4\par}#5\addvspace{1.3mm}}
\newcommand\ex[2]{\kr@ex{}{#1}{#2}{}{}}
\newcommand\exok[2]{\kr@ex{○}{#1}{#2}{}{}}
\newcommand\exno[2]{\kr@ex{×}{#1}{}{#2}{\nobreak}} % 错句后面跟着对的，两句不分在两页

% ---------- 习题 ----------
\newcounter{krq}
\def\@listi{\leftmargin2em\labelwidth1.4em\labelsep.6em\topsep.6mm\parsep0pt\itemsep0pt}\let\@listI\@listi
% 题干第一段后面不分页；紧跟短文、表格、图时，题干也不和它们分家
% 三位数的题号往左伸出一点，题干照样从 6 mm 开始
\newcommand\kr@qnum{\setbox\z@\hbox{\sffamily\bfseries\thekrq}\ifdim\wd\z@>5mm \kern\dimexpr4.9mm-\wd\z@\relax\box\z@\kern1.1mm\else\hbox to6mm{\box\z@\hss}\fi}
\newcommand\question[1]{\par\addvspace{1.8mm}\refstepcounter{krq}{\hangindent6mm\hangafter1\noindent\kr@qnum
  \let\kr@par\par\def\par{\let\par\kr@par\kr@par\nobreak}#1\kr@par}\@ifnextchar\begin{\nobreak}{}}
\newcommand\questionkeep[1]{\question{#1}\nobreak} % 后面跟表格时用，题目不和表格分家
% 四个选项按最宽的一个自动排成 4、2、1 列
\newcommand\choices[4]{\nobreak\begingroup\kosetup\fontsize{10.5pt}{17.5pt}\selectfont
  \setbox0\vbox{\halign{##\cr① #1\cr② #2\cr③ #3\cr④ #4\cr}}\dimen0\dimexpr\hsize-6mm\relax\dimen2\dimexpr\wd0+3mm\relax
  \def\kr@c##1##2{\hbox to\dimen4{##1 ##2\hss}}%
  \ifdim4\dimen2<\dimen0 \dimen4\dimexpr\dimen0/4\relax\hbox{\hskip6mm\kr@c①{#1}\kr@c②{#2}\kr@c③{#3}\kr@c④{#4}}%
  \else\ifdim2\dimen2<\dimen0 \dimen4\dimexpr\dimen0/2\relax\hbox{\hskip6mm\kr@c①{#1}\kr@c②{#2}}\nobreak\hbox{\hskip6mm\kr@c③{#3}\kr@c④{#4}}%
  \else\dimen4\dimen0\hbox{\hskip6mm\kr@c①{#1}}\nobreak\hbox{\hskip6mm\kr@c②{#2}}\nobreak\hbox{\hskip6mm\kr@c③{#3}}\nobreak\hbox{\hskip6mm\kr@c④{#4}}\fi\fi
  \endgroup}
% 一串词，空格隔开，可以在词之间换行
\newcommand\krlist[1]{\directlua{for w in ("\luaescapestring{\detokenize{#1}}"):gmatch("\csstring\%S+") do tex.sprint("\\mbox{\\ko{"..w.."}}\\hskip1.1em plus.4em minus.3em\\penalty0 ") end}\unskip}
% 描红格，放在课末，行数按剩余版面自动定
\newcommand\kr@cell[2]{\fboxsep0pt\fboxrule.35pt{\color{krslate!45}\fbox{\hbox to11.2mm{\hss\vrule width0pt height8.1mm depth3.1mm{\color{#1}\kosetup\kosans\fontsize{23pt}{23pt}\selectfont #2}\hss}}}\hskip-.35pt}
\newcommand\kr@row[1]{\hbox attr\kr@fullattr=1 to\hsize{#1\hss}\nointerlineskip\kern-.35pt}
\newcommand\writegrid[2]{\par\penalty\z@\directlua{krbook.grid("\luaescapestring{\detokenize{#2}}","#1")}\par}
\newcommand\blank[1][3em]{\mbox{(\hspace{#1})}}
% 站牌：谚文、汉字、罗马字。\krsigns{\krsign{창동}{倉洞}{Chang-dong}…}，一行放四块，按通栏排
\newcommand\krsign[3]{\hbox to35.5mm{\fboxsep0pt\fboxrule.4pt{\color{krslate}\fbox{\vbox{\hsize35.2mm\hrule height1.1mm
  \hbox to\hsize{\hss\vrule width0pt height8.4mm depth2.2mm{\color{black}\kosetup\kosans\bfseries\fontsize{17pt}{17pt}\selectfont #1}\hss}%
  \hbox to\hsize{\hss\vrule width0pt height3mm depth1.7mm{\krhan{\fontsize{9.3pt}{9.3pt}\selectfont #2}\hskip2mm\color{krslate}\normalfont\fontsize{8pt}{8pt}\selectfont #3}\hss}}}}\hss}\hskip1mm\relax}
\newcommand\krsigns[1]{\par\addvspace{2mm}\hbox attr\kr@fullattr=1 to\hsize{#1\hss}\nobreak\vskip-.4mm\relax}
% 名片：\krcards{\krnamecard{右上角的头衔}{\krboardline{…}…}…}，一行两张，名字留空
\newcommand\krnamecard[2]{\hbox to72.5mm{\fboxsep2.6mm\fboxrule.4pt{\color{krslate}\fbox{\begin{minipage}{\dimexpr71mm-5.2mm-.8pt}\normalcolor\parindent0pt\kosetup
  \hbox to\hsize{{\color{krslatebg}\vrule width30mm height4.2mm depth1mm}\hfil\kosans\bfseries\fontsize{11.5pt}{24pt}\selectfont\K{#1}}\vspace{1.4mm}\fontsize{10pt}{19pt}\selectfont#2\end{minipage}}}\hss}}
\newcommand\krcards[1]{\par\addvspace{1.6mm}\hbox attr\kr@fullattr=1 to\hsize{#1\hss}\nobreak\vskip.4mm\relax}
% 菜单、告示、海报：通栏的方框，标题居中。\krboardhead 小标题，\kritem{名称}{价钱}，\krboardline 一行字
\newbox\kr@board
\newenvironment{krboard}[1]{\par\addvspace{2.6mm}\begin{lrbox}{\kr@board}\begin{minipage}{\dimexpr\fullw-10mm}\normalcolor\parindent0pt
  \hbox to\hsize{\hss\kosetup\kosans\bfseries\fontsize{17pt}{24pt}\selectfont #1\hss}\vspace{1mm}\kosetup\fontsize{10.5pt}{21pt}\selectfont}%
  {\end{minipage}\end{lrbox}\hbox attr\kr@fullattr=1 to\hsize{\fboxsep4.6mm\fboxrule.6pt{\color{krslate}\fbox{\usebox\kr@board}}\hss}\par\addvspace{2.6mm}}
\newcommand\krboardhead[1]{{\leavevmode\vrule width0pt height16pt\kosans\bfseries\color{krslate}\K{#1}\par}\nobreak\vspace{.6mm}}
\newcommand\kritem[2]{\hbox to\hsize{\K{#1}\hskip2mm{\color{krslate!45}\leaders\hbox to1.6mm{\hss.\hss}\hfill}\hskip2mm#2}}
\newcommand\krboardline[1]{\K{#1}\par}
% 汉文原文，字形用韩国的写法
% 中世韩语原文和行内的古谚文
\newenvironment{krold}{\par\addvspace{1.6mm}\begingroup\leftskip1em\rightskip1em plus1fil\parindent0pt\kosetup\koold\fontsize{11.5pt}{21pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
\newcommand\kold[1]{{\kosetup\koold #1}}
% 加了悬吐的汉文。\hm{學而時習之}{학이시습지}면 \hm{不亦說乎}{불역열호}아
\newcommand\hm[2]{\directlua{krbook.hm("\luaescapestring{#1}","\luaescapestring{#2}")}}
\newenvironment{krhanmun}{\par\addvspace{1.6mm}\begingroup\leftskip1em\rightskip1em plus1fil\parindent0pt\kosetup\fontsize{11.5pt}{24pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
\newenvironment{original}{\par\addvspace{1.6mm}\begingroup\leftskip1em\rightskip1em\parindent0pt\hanjafont\fontsize{11.5pt}{20pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
% 命令行，照原样排
\newenvironment{krcode}{\par\addvspace{1.6mm}\begingroup\obeylines\obeyspaces\parindent1em\ttfamily\fontsize{9.3pt}{15pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
% 小字
\newenvironment{krsmall}{\par\begingroup\parindent0pt\fontsize{8pt}{13pt}\selectfont\raggedright}{\par\endgroup}
% 一课的答案，放在课末。这里没有旁注，排成通栏
\newenvironment{kranswers}{\begin{wide}\sect{答案}\begin{krsmall}}{\end{krsmall}\end{wide}}

% ---------- 排在附册的内容 ----------
% krscript 听力原文，krtestkey 测试答案，\krcredit 一篇阅读的出处，krorigin 例句等零散材料的出处，\krcite 引用文献（条目在 data/refs.tsv）
% 编整册时不排，由附册从源文件里收。单编一课时先存下来，另起一页排在最后
\ExplSyntaxOn
\tl_new:N\g_kr_scripts_tl \tl_new:N\g_kr_keys_tl \tl_new:N\g_kr_origins_tl
\NewDocumentEnvironment{krscript}{+b}{\tl_gput_right:Nn\g_kr_scripts_tl{#1\par}}{}
\NewDocumentEnvironment{krtestkey}{+b}{\tl_gput_right:Nn\g_kr_keys_tl{#1\par}}{}
\NewDocumentEnvironment{krorigin}{+b}{\tl_gput_right:Ne\g_kr_origins_tl{\exp_not:N\kroriginrow{\kr@uname}{\exp_not:n{#1}}}}{}
% \krcredit{篇名}{作者和出处}：在阅读下面排一行，附册“材料出处”再列一次，带网址。做法、协议和条件查 data/，不用自己写
\NewDocumentCommand\krcredit{mm}{\directlua{krbook.credit("\luaescapestring{\detokenize{#1}}")}
  \par\addvspace{1.2mm}{\noindent\fontsize{8pt}{13pt}\selectfont\color{krslate}\kr@crdo #2。\kr@crlic。\par}
  \tl_gput_right:Ne\g_kr_origins_tl{\exp_not:N\kroriginrow{\kr@uname}{\exp_not:V\kr@crdo\exp_not:n{#2。}\exp_not:V\kr@crlic\exp_not:n{。\krurl}{\exp_not:V\kr@crurl}}}}
\NewDocumentCommand\krsinglenotes{}{\ifkr@book\else\kr@endpage\krwidepages
  \tl_if_empty:NF\g_kr_scripts_tl{\sect{听力原文}\begin{krtracks}\tl_use:N\g_kr_scripts_tl\end{krtracks}}
  \tl_if_empty:NF\g_kr_keys_tl{\sect{答案}\begin{krkeylist}\tl_use:N\g_kr_keys_tl\end{krkeylist}}
  \directlua{if~krbook.cited()~then~tex.sprint("\\sect{参考文献}\\krrefs")~end}
  \tl_if_empty:NF\g_kr_origins_tl{\sect{出处}\begin{krsmall}\tl_if_in:NnT\g_kr_origins_tl{Tatoeba}{\krtatoeba}\tl_use:N\g_kr_origins_tl\end{krsmall}}\fi}
\ExplSyntaxOff
\newcommand\kroriginrow[2]{\par\addvspace{1.2mm}\noindent\textbf{#1}\quad #2\par}
% 两栏。\maxbalancingoverflow 不许栏高超过页面。multicols 试排放不下时会先报一次超高再改排，
% 这一次不算，所以让它别报；真的超高由 KRCHECK 查
\ExplSyntaxOn
\regex_replace_once:nnN{\c{vfuzz}\c{z@}}{\c{vfuzz}\c{maxdimen}}\balance@columns
\ExplSyntaxOff
\newenvironment{kr@twocols}[1]{\par\nobreak\begingroup\columnsep6mm\multicolsep0pt\premulticols0pt\postmulticols0pt\maxbalancingoverflow0pt\begin{multicols}{2}\raggedcolumns\raggedright\parindent0pt#1\selectfont}{\end{multicols}\endgroup}
% 测试答案。\krkey{题号}{答案}{说明}，折行时和说明对齐
\newenvironment{krkeylist}{\kr@twocols{\fontsize{8pt}{13pt}}}{\endkr@twocols}
\newcommand\krkey[3]{\par{\leftskip11mm\parindent\z@\leavevmode\llap{\setbox\z@\hbox{\textbf{#1}\hskip.8mm}\ifdim\wd\z@<5.4mm \setbox\z@\hbox to5.4mm{\unhbox\z@\hss}\fi
  \hbox to11mm{\box\z@ #2\hss}}#3\par}}
\newcommand\krkeys{\directlua{krbook.keys()}}
% 附册里几份答案接着排。一页只剩两行的位置时，下一份的标题另起一页
\newcommand\krlistroom{\par\penalty\z@\ifdim\pagetotal>\z@\ifdim\dimexpr\pagegoal-\pagetotal<18mm \kr@endpage\fi\fi}
% 听力原文，字大一点，念起来方便。\krtrack{题号}{\krvoice{谁}{说的话}…}
\newenvironment{krtracks}{\kr@twocols{\fontsize{9.3pt}{15.6pt}}}{\endkr@twocols}
\newcommand\krtrack[2]{\par\addvspace{2mm}{\fontsize{8pt}{13pt}\selectfont\textbf{第 #1 题}\par\nobreak}#2\par}
\newcommand\krvoice[2]{\par\hangindent10mm\hangafter1\noindent\hbox to10mm{\fontsize{8pt}{12pt}\selectfont\kosans\bfseries\color{krslate}#1\hss}\ko{#2}\par}
\newcommand\krscripts{\directlua{krbook.scripts()}}
\newcommand\krorigins{\begin{krsmall}\directlua{krbook.origins()}\end{krsmall}}
\newcommand\krmore{\par\addvspace{1.6mm}\directlua{krbook.more()}\par}
\newcommand\krmorerow[3]{\par{\noindent\fontsize{9.3pt}{15.6pt}\selectfont\textbf{网上延伸}\enspace\krhref{#1}{《#2》}\hskip.5em #3，网址在附册\par}}
\newcommand\krtatoeba{Tatoeba 的例句取自 tatoeba.org，协议是 \directlua{krbook.license("CC-BY-2.0-FR")}，作者都自认是韩语母语者。数字是句子编号，后面是作者。本书删改过，词尾换成了学过的形式。\par}
\newcommand\krlictext[1]{\par\addvspace{1.2mm}\noindent\textbf{协议全文}\quad #1\par}
\newcommand\krtopicrows{\directlua{krbook.topics()}}
\newcommand\krlimitrows{\directlua{krbook.limits()}}
\newcommand\krlinks{\begin{krsmall}\directlua{krbook.links()}\end{krsmall}}
\newcommand\krlinkrow[5]{\par\hangindent27mm\hangafter1\noindent\makebox[27mm][l]{#1}《#2》#3\quad #4\quad\krurl{#5}\par}
\newcommand\krdate{\number\year-\two@digits\month-\two@digits\day}
\newcommand\krvolumerows{\directlua{krbook.volumes()}}
\newcommand\krbindrows{\directlua{krbook.bindrows()}} % 装成一本一本的书：页码范围、页数、书脊
\newcommand\krledger{\directlua{krbook.ledger()}}
\newcommand\krnum[2]{\directlua{krbook.count("#1","#2")}} % 数据表里符合条件的行数：\krnum{grammar.tsv}{册=1,讲法=平移}
\newcommand\krprogress{\directlua{krbook.progress()}}
\newcommand\krcite[1]{\directlua{krbook.cite("#1")}}
\newcommand\krrefs{\begin{krsmall}\directlua{krbook.refs()}\end{krsmall}}
\newcommand\krurl[1]{\directlua{krbook.url("\luaescapestring{\detokenize{#1}}")}} % 可以点开的网址，长了能在斜杠后面换行
\newcommand\krhref[2]{\directlua{krbook.link("\luaescapestring{\detokenize{#1}}")}#2\pdfextension endlink\relax}
\newcommand\krgoto[2]{\leavevmode\pdfextension startlink attr{/Border[0 0 0]} goto name{#1}\relax #2\pdfextension endlink\relax}

% ---------- 整册：前部、正文 ----------
\newcommand\krfront{\kr@booktrue\directlua{krbook.infront=true}\kr@width{\fullw}\pagenumbering{roman}}
\newcommand\krmain{\kr@recto\directlua{krbook.front_done()}\kr@width{108mm}\pagenumbering{arabic}}
\newcommand\krwidepages{\kr@width{\fullw}\global\let\kr@openchapter\kr@flow}
% 前言、凡例、索引等的标题：\krchapter[小字说明]{标题}。附册里接着上一节排，剩的地方不到 70 mm 才另起一页
% \penalty0 让 TeX 先把放不下的几行送到下一页，再量还剩多少
\newcommand\kr@flow{\par\ifdim\pagetotal>0pt \penalty\z@\fi\ifdim\pagetotal>0pt \ifdim\dimexpr\pagegoal-\pagetotal<70mm \kr@endpage\else\addvspace{9mm}\fi\fi}
\let\kr@openchapter\kr@endpage
\newcommand\krchapter[2][]{\kr@openchapter\kr@chapter{#2}{#1}}
\newcommand\kr@chapter[2]{\edef\kr@tmp{krc\directlua{krbook.nchap=(krbook.nchap or 0)+1 tex.sprint(krbook.nchap)}}%
  \kr@dest{\kr@tmp}\kr@outline{\kr@tmp}{0}{#1}\gdef\kr@hunit{#1}\addcontentsline{toc}{krchap}{#1}%
  \begingroup\attribute\kr@headattr=1 \hbox to\hsize{\vrule width0pt height15pt depth7.5pt{\sffamily\bfseries\fontsize{17pt}{23pt}\selectfont\color{krslate}#1}\hfil{\fontsize{9.3pt}{14pt}\selectfont #2}}%
  \nobreak\hrule height.8pt\endgroup\nobreak\vspace{3.4mm}}
% 按 data/units.tsv 的顺序排完全册：写好的课收进来，没写的排计划卡片
\newcommand\krunits{\directlua{krbook.units_all()}}
\newcommand\krcontents{\kr@endpage{\let\addcontentsline\@gobblethree\kr@chapter{目录}{\directlua{if krbook.unwritten() > 0 then tex.sprint("灰色的课还没写") end}}}\@starttoc{toc}}
\newcommand*\l@krchap[2]{\directlua{krbook.tocchap("\luaescapestring{#1}","#2")}}
\newcommand*\l@krpart[2]{\directlua{krbook.tocpart("#1","#2")}}
\newcommand*\l@krunit[2]{\directlua{krbook.tocunit("#1","#2")}}
\newcommand*\l@krtest[2]{\directlua{krbook.toctest("#1","#2")}}
\newcommand\kr@tocpart[3]{\par\addvspace{3mm}\hbox to\hsize{\vrule width0pt height10pt depth4.6pt{\sffamily\fontsize{10pt}{14pt}\selectfont\color{krslate}#1\quad\textbf{#2}\hfil #3}}\nobreak\hrule height.4pt\nobreak\vspace{1mm}}
% 号码、标题、学完能做、页码、颜色
\newcommand\kr@tocrow[5]{\par{\noindent\fontsize{9.3pt}{15.2pt}\selectfont\setbox0\hbox{#2}\hbox to\hsize{{\color{#5}\hbox to7mm{\sffamily #1\hss}\ifdim\wd0<54mm \hbox to54mm{#2\hfil}\else#2\hskip3mm\fi{\fontsize{8pt}{12pt}\selectfont #3}\hfil\hskip2mm#4}}\par}}

% ---------- 附册的索引 ----------
% 一条：印在页眉上的词、内容、册-课。号码靠右，放不下时换到下一行，还是靠右
% 页眉的记号要放在段落里面，放在段落前面，字母标题就会和第一条分在两栏
\NewMarkClass{kridx}
\newcommand\kridx[3]{\par\hangindent1em\hangafter1\noindent\InsertMark{kridx}{#1}#2\nobreak\hfill\penalty50\hskip.6em\null\nobreak\hfill\hbox{#3}\par}
% 字母标题连同上面的空当正好占两行，各栏的行就对得齐
\newcommand\kridxhead[1]{\par\addvspace{13pt}{\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{10pt}{13pt}\selectfont\ko{\kosans\bfseries #1}\par}\nobreak}
% \krindex[小字说明]{g/w/h}{标题}{引导语}：每种索引另起一页，可以单独打印
\newcommand\krindex[4][]{\kr@endpage\kr@chapter{#3}{#1}#4\gdef\kr@hguide{\ko{\FirstMark{kridx}} ～ \ko{\LastMark{kridx}}}%
  \begin{multicols}{\directlua{tex.sprint(krbook.index_columns["#2"])}}\columnsep5mm\raggedcolumns\raggedright\parskip0pt\parindent0pt\fontsize{8pt}{13pt}\selectfont\directlua{krbook.index["#2"]()}\end{multicols}%
  \kr@endpage\global\let\kr@hguide\@empty}
\newcommand\krpending[1]{\directlua{if krbook.pending() then tex.sprint("\luaescapestring{#1}") end}} % 还有课没写时才印

% ---------- 页眉页脚 ----------
% 外侧是课号、课名和页码，内侧是书名或部名；索引的内侧是这一页的首尾两条。整册的颜色说明在凡例里，单编一课时才印在页脚
\newcommand\kr@hguide{}
\newcommand\kr@hinner[1]{\ifx\kr@hguide\@empty#1\else\kr@hguide\fi}
\newcommand\kr@hnumber{{\fontsize{10pt}{10pt}\selectfont\bfseries\kr@uname}}
\newcommand\kr@legend{\ifkr@book\else\directlua{if krbook.level >= 3 then tex.sprint("\\krlegendtext") end}\fi}
\newcommand\krlegendtext{\krhan{\kosans 漢}\,汉字\quad\ko{\krgram{는}}\,助词和词尾\quad\ko{\krtarget{서}}\,本课新语法\quad{\begingroup\directlua{krbook.newmark("sound")}\ko{ㅇㅇ}\endgroup}\,读音和拼写不同}
\newcommand\kr@small{\kr@noattr\zhsetup\normalcolor\fontsize{8pt}{10pt}\selectfont\sffamily}
\newcommand\kr@folio{{\normalfont\fontsize{10pt}{10pt}\selectfont\thepage}}
\def\ps@kr{%
  \def\@oddhead{\kr@small\hbox to\fullw{\kr@hinner\kr@hpart\hfill\kr@hunit}\hss}%
  \def\@oddfoot{\kr@small\hbox to\fullw{\kr@legend\hfill\kr@folio}\hss}%
  \def\@evenhead{\kr@small\hskip-\dimexpr\fullw-\textwidth\relax\hbox to\fullw{\kr@hunit\hfill\kr@hinner\kr@hbook}\hss}%
  \def\@evenfoot{\kr@small\hskip-\dimexpr\fullw-\textwidth\relax\hbox to\fullw{\kr@folio\hfill\kr@legend}\hss}}
\pagestyle{kr}
% 分页发生在通栏或标题里时，页眉页脚的盒子会带上那里的标记，出页时被当成通栏再移一次，所以排页眉前先清掉
\AtBeginDocument{\output\expandafter{\expandafter\kr@noattr\the\output}}
\renewcommand\normalsize{\fontsize{10pt}{17pt}\selectfont}\normalsize
\parindent2em\raggedbottom\frenchspacing\clubpenalty10000\widowpenalty10000
% 胶装的页数要是偶数，印刷版不够就在最后补一页空白
\AtEndDocument{\krsinglenotes\directlua{krbook.chapter_end=true}%
  \ifkr@print\ifkr@book\clearpage\ifodd\ReadonlyShipoutCounter\directlua{krbook.padded=1}\thispagestyle{empty}\null\fi\fi\fi}
% 阅读器打开整册时，左右两页并排显示
\AddToHook{enddocument/afterlastpage}{\pdfextension info{/Title (\directlua{tex.sprint(-2,krbook.utf16(krbook.title()))}) /Subject (\directlua{tex.sprint(-2,krbook.utf16("CC BY-NC 4.0，另有注明的除外"))})}%
  \ifkr@book\pdfextension catalog{/PageLayout/TwoPageRight/PageMode/UseOutlines \directlua{tex.sprint(-2,krbook.pagelabels())}}\fi
  \directlua{krbook.finish()}}
