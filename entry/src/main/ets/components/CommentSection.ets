/**
 * 评论区页面组件
 *
 */

import { SingleComment } from '../model/CommentCard';
import { CommentCardComponent } from './CommentCardComponent';
import { getCommentList } from '../api/CommentApi';
import { formatCount } from '../api/CommonApi';
import { LengthMetrics } from '@kit.ArkUI';
import { BasicDataSource } from '../utils/BasicDataSource';

@Component
export struct CommentSection {
  @StorageProp('AccentColor') accentColor: string = '#FB7299';
  @Consume('pageStack') pageStack: NavPathStack;
  @Prop @Watch('onAidChanged') aid: string = '';
  @Prop type: number[] = [1];
  @State commentCount: number = 0;
  private commentDS: BasicDataSource<SingleComment> = new BasicDataSource<SingleComment>();
  @State totalCount: number = 0;
  @State isLoading: boolean = false;
  @State isRefreshing: boolean = false;
  @State hasMore: boolean = true;
  @State firstLoad: boolean = true;
  @State errorMessage: string = '';
  @State currentSort: number = 1; // 1=按热度(赞)  0=按时间
  private currentPage: number = 1;
  private seen: Set<string> = new Set<string>();
  private requestId: number = 0;

  aboutToDisappear(): void {
    this.requestId++;
  }

  // sort 值：API 中 0=时间 1=赞 2=回复
  // UI 按热度 → API sort=1；UI 按时间 → API sort=0

  aboutToAppear(): void {
    if (this.type === undefined || this.type === null) {
      this.type = [1];
    }
    console.info('[CommentSection] aboutToAppear, aid=' + this.aid);
    if (this.aid !== '') {
      this.loadComments(true);
    }
  }

  onAidChanged(): void {
    this.requestId++;
    this.isLoading = false;
    this.firstLoad = true;
    this.commentDS.resetData([]);
    this.commentCount = 0;
    if (this.aid !== '') { this.loadComments(true); }
  }

  // ===== 数据加载 =====

  build() {
    Column() {
      this.MainContent()
    }
    .width('100%').height('100%')
  }

  // ==========================
  @Builder
  MainContent() {
    if (this.firstLoad && this.isLoading && this.commentCount === 0) {
      // 首次加载中
      Column() {
        LoadingProgress().width(40).height(40).color(this.accentColor)
        Text('加载中...').fontSize(15).fontColor('#666666').margin({ top: 12 })
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else if (this.commentCount === 0) {
      // 没有评论
      Column() {
        Text(this.errorMessage || '暂无评论').fontSize(14).fontColor('#888888')
          .textAlign(TextAlign.Center).lineHeight(20)
        Text('点击刷新').fontSize(13).fontColor(this.accentColor).margin({ top: 16 })
          .onClick(() => {
            this.handleRefresh();
          })
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      Refresh({ refreshing: this.isRefreshing }) {
        List({ space: 0 }) {
          ListItem() {
            Column().height('14%')
          }

          // ─── 顶部：评论数 + 排序（垂直摆放，放在 List 第一项） ───
          ListItem() {
            Column() {
              Text('评论'
                + (this.totalCount > 0 ? ' ' + formatCount(this.totalCount) : ''))
                .fontSize(15)
                .fontColor('#EEEEEE')

              Row({ space: 10 }) {
                Text('按热度')
                  .fontSize(12)
                  .fontColor(this.currentSort === 1 ? this.accentColor : '#777777')
                  .fontWeight(this.currentSort === 1 ? FontWeight.Medium : FontWeight.Regular)
                  .onClick(() => {
                    this.toggleSort(1);
                  })

                Text('按时间')
                  .fontSize(12)
                  .fontColor(this.currentSort === 0 ? this.accentColor : '#777777')
                  .fontWeight(this.currentSort === 0 ? FontWeight.Medium : FontWeight.Regular)
                  .onClick(() => {
                    this.toggleSort(0);
                  })
              }
              .margin({ top: 6 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ top: 8, bottom: 8 })
          }

          // ─── 评论卡片（紧凑模式） ───
          LazyForEach(this.commentDS, (item: SingleComment) => {
            ListItem() {
              CommentCardComponent({ comment: item, isExpand: false })
            }
            .onClick(() => {
              this.onCommentTap(item);
            })
          }, (item: SingleComment) => item.rpid.toString())

          // ─── 底部加载更多指示 ───
          ListItem() {
            Row() {
              if (this.isLoading) {
                LoadingProgress().width(18).height(18).color(this.accentColor)
                Text('加载更多...').fontSize(12).fontColor('#777777').margin({ left: 6 })
              } else if (!this.hasMore && this.commentCount > 0) {
                Text('— 没有更多了 —').fontSize(12).fontColor('#555555')
              }
            }
            .width('100%').justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 16 })
          }

          ListItem() {
            Column().height('14%')
          }
        }
        .width('100%')
        .height('110%')
        .onReachEnd(() => {
          this.handleLoadMore();
        })
        .edgeEffect(EdgeEffect.Spring)
        .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(20) })
        .padding({ left: 14, right: 14 })
        .cachedCount(1)
      }
      .onRefreshing(() => {
        this.handleRefresh();
      })
      .refreshOffset(60)
      .width('100%').height('100%')
    }
  }

  private async loadComments(isRefresh: boolean): Promise<void> {
    if (this.isLoading || this.aid === '') {
      return;
    }
    const request = ++this.requestId;
    const page = isRefresh ? 1 : this.currentPage;
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const result = await getCommentList(this.aid, page, 10, this.currentSort, this.type);
      if (request !== this.requestId) { return; }
      if (isRefresh) { this.seen.clear(); }
      const items = result.list.filter((comment: SingleComment) => {
        if (this.seen.has(comment.rpid)) { return false; }
        this.seen.add(comment.rpid);
        comment.oid = this.aid;
        comment.type = result.activeType;
        return true;
      });
      if (isRefresh) {
        this.commentDS.resetData(items);
      } else {
        this.commentDS.appendData(items);
      }
      this.totalCount = result.allCount;
      this.commentCount = this.commentDS.totalCount();
      this.hasMore = result.hasMore;
      this.currentPage = page + 1;
      this.firstLoad = false;
    } catch (_) {
      if (request === this.requestId) { this.errorMessage = '评论加载失败'; }
    } finally {
      if (request === this.requestId) {
        this.isLoading = false;
        this.isRefreshing = false;
      }
    }
  }

  private handleRefresh(): void {
    if (this.isLoading) { return; }
    this.isRefreshing = true;
    this.errorMessage = '';
    this.loadComments(true);
  }

  private handleLoadMore(): void {
    if (!this.isLoading && this.hasMore) {
      this.loadComments(false);
    }
  }

  // ===== 构建 =====

  private toggleSort(sort: number): void {
    if (this.currentSort === sort) {
      return;
    }
    this.requestId++;
    this.isLoading = false;
    this.currentSort = sort;
    this.firstLoad = true;
    this.commentDS.resetData([]);
    this.commentCount = 0;
    this.loadComments(true);
  }

  // ==========================
  //        主内容区

  private onCommentTap(comment: SingleComment): void {
    this.pageStack.pushPath({ name: 'CommentPage', param: comment });
    console.info('[Comment] tap rpid=' + comment.rpid);
  }
}
