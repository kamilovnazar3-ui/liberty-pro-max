#pragma once
#include <algorithm>
#include <cmath>

namespace liberty_touch {
// UIKit provides normalized positions. The game loop owns the physical
// button edges. Callers serialize all changes with the overlay's mutex.
struct PausePointer {
  struct Point { double x=0, y=0; };
  bool active=false, tracking=false, ended=false, down=false;
  int attempts=0, button=0;
  Point start, latest;
  struct Axis {
    double previous=0, sent=0, gain=1;
    int correction(double pos, double target, int pixels) {
      double actual=(pos-previous)*pixels;
      if (std::abs(sent)>=3 && actual/sent>0.05 && pos>0 && pos<1)
        gain=std::clamp(actual/sent,0.125,8.0);
      else if (std::abs(sent)>=3 && ((pos==1 && target<1 && sent>0) ||
                                      (pos==0 && target>0 && sent<0)))
        gain=std::min(8.0,gain*2);
      previous=pos;
      double delta=(target-pos)*pixels;
      sent=std::abs(delta)<=std::max(1.0,gain*.55) ? 0 : std::round(delta/gain);
      return int(sent);
    }
  } x,y;

  bool begin(Point p,int b) {
    if (!active || tracking) return false;
    tracking=true;
    button=b;
    start=latest=p;
    attempts=0;
    x.sent=y.sent=0;
    return true;
  }
  template<class Button> void reset(Button emit) {
    if (down) emit(button,false);
    tracking=ended=down=false;
    attempts=0;
  }
  template<class Move,class Button>
  void frame(double px,double py,int width,int height,Move move,Button emit) {
    if (!tracking) return;
    if (!active || !(px>=0 && px<=1 && py>=0 && py<=1) ||
        width<=0 || height<=0 || width>65536 || height>65536) {
      reset(emit);
      return;
    }
    const Point target=down ? latest : start;
    int dx=x.correction(px,target.x,width), dy=y.correction(py,target.y,height);
    if (dx || dy) {
      // Never click an unrelated row when a menu locks or hides its cursor.
      if ((!down || ended) && ++attempts>10) { reset(emit); return; }
      move(dx,dy);
      return;
    }
    if (!down) {
      emit(button,true);
      down=true;
      attempts=0;
    } else if (ended) reset(emit);
  }
};
}
