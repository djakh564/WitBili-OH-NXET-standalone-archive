import { ArcSwiper } from '@kit.ArkUI';
import { VideoCard } from '../model/ContentCard';
import { VideoDetailArc } from '../components/VideoDetail';
import { VideoRelatedRecommend } from '../components/VideoRelatedRecommend';
import { CommentSection } from '../components/CommentSection';
import { bv2av } from '../api/CommonApi';

@Component
export struct VideoDetailPage {
  @StorageProp('AccentColor') accentColor: string = '#FB7299';
  @StorageProp('PureBlack') pureBlack: boolean = false;
  @Consume('pageStack') pageStack: NavPathStack;
  @State commentsVisited: boolean = false;
  @State relatedVisited: boolean = false;
  // ==== 资源定义 ====
  @State pageParam: VideoCard = new VideoCard();

  build() {
    NavDestination() {
      ArcSwiper() {
        //视频详情页
        Column() {
          VideoDetailArc({ pageParam: this.pageParam })
        }

        //评论区页
        Column() {
          if (this.commentsVisited && this.pageParam.aid > 0) {
            CommentSection({ aid: this.pageParam.aid.toString(), type: [1, 5] })
          }
        }.width('100%').height('100%')

        //视频推荐页
        Column() {
          if (this.relatedVisited) {
            VideoRelatedRecommend({ aid: this.pageParam.aid, bvid: this.pageParam.bvid })
          }
        }.width('100%').height('100%')
      }
      .indicator(false)
      .onChange((index: number) => {
        if (index === 1) { this.commentsVisited = true; }
        if (index === 2) { this.relatedVisited = true; }
      })
      .height('100%')
      .width('100%')

      Row() {
        Text('<').fontSize(18).fontColor(this.accentColor).width(24).textAlign(TextAlign.Center)
        Text('返回').fontSize(15).fontColor('#EEEEEE').margin({ left: 4 })
      }
      .width('30%')
      .position({ x: 80, y: 8 })
      .padding({ left: 2, top: 8, bottom: 8 })
      .borderRadius(10)
      .backgroundColor('rgba(22,22,22,0.6)')
      .onClick(() => {
        if (this.pageStack) {
          this.pageStack.pop();
        }
      })
    }
    .height('100%')
    .width('100%')
    .backgroundColor(Color.Black)
    .backgroundImage(this.pureBlack ? '' : $r('app.media.oobe'))
    .hideBackButton(true)
    .hideTitleBar(true)
    .onReady((context: NavDestinationContext) => {
      let incoming: VideoCard = context.pathInfo.param as VideoCard;
      if (incoming && (incoming.bvid || incoming.aid > 0)) {
        if (incoming.aid <= 0 && incoming.bvid) {
          incoming.aid = bv2av(incoming.bvid);
        }
        this.pageParam = incoming;
      }
    })
  }
}
