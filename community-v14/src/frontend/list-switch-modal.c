/* Included by modal-frontend.c to share the game options renderer. */
static void *list_joystick, *list_icon[2], *list_icon_renderer;
static bool list_frame, list_visible, list_prompt;

void cha_list_carousel_frame(void *joystick)
{
    if (getenv("CHA_LIST_SESSION")) {
        list_frame=true;
        list_joystick=joystick;
    }
}

void cha_list_renderer_destroyed(void *renderer)
{
    finish_list_transition(renderer);
    if (renderer==list_icon_renderer) {
        for (unsigned i=0;i<2;++i) {
            if (list_icon[i]) sdl.destroy_texture(list_icon[i]);
            list_icon[i]=NULL;
        }
        list_icon_renderer=NULL;
    }
}

static short list_axis(int component)
{
    static short (*axis)(void *,int);
    if (!axis) axis=dlsym(RTLD_NEXT,"SDL_JoystickGetAxis");
    return axis && list_joystick ? axis(list_joystick,component) : 0;
}

bool cha_list_corner_focused(void)
{
    return list_visible && list_axis(0)<-12000 && list_axis(1)>12000;
}

static unsigned list_buttons(void)
{
    static unsigned char (*button)(void *,int);
    if (!button) button=dlsym(RTLD_NEXT,"SDL_JoystickGetButton");
    unsigned pressed=0;
    if (button && list_joystick)
        for (int i=0;i<8;++i)
            if (button(list_joystick,i)) pressed|=1u<<i;
    return pressed;
}

int SDL_PollEvent(void *output)
{
    if (!sdl.poll_event) sdl.poll_event=dlsym(RTLD_NEXT,"SDL_PollEvent");
    if (!sdl.poll_event) return 0;
    int result;
    while ((result=sdl.poll_event(output))>0 && output && list_visible && list_joystick) {
        union sdl_event *event=output;
        if (list_switch_pending && event->type>=0x600u && event->type<=0x604u)
            continue;
        if (event->type!=0x603u || event->bytes[12]>=6 || !cha_list_corner_focused())
            break;
        static int (*instance)(void *);
        int which;
        memcpy(&which,event->bytes+8,sizeof(which));
        if (!instance) instance=dlsym(RTLD_NEXT,"SDL_JoystickInstanceID");
        if (!instance || instance(list_joystick)!=which) break;
        list_prompt=true;
    }
    return result;
}

static void paint_list_icon(void *renderer, const struct rect *area)
{
    unsigned focus=cha_list_corner_focused();
    if (list_icon_renderer!=renderer) {
        list_icon_renderer=renderer;
        void *(*load)(const char *)=dlsym(RTLD_NEXT,"IMG_Load");
        const char *theme=getenv("LUCKY");
        const char *paths[2]={"/opt/capcom/cha-list-icon.png","/opt/capcom/cha-list-icon-over.png"};
        if (theme && !strcmp(theme,"10")) {
            paths[0]="/opt/capcom/cha-list-icon-gold.png";
            paths[1]="/opt/capcom/cha-list-icon-gold-over.png";
        }
        for (unsigned i=0;load && i<2;++i) {
            void *surface=load(paths[i]);
            if (surface) {
                list_icon[i]=sdl.create_texture(renderer,surface);
                sdl.free_surface(surface);
            }
        }
    }
    const struct rect icon={area->w*25/1920,area->h*996/1080,
                            area->w*76/1920,area->h*84/1080};
    if (list_icon[focus]) sdl.copy(renderer,list_icon[focus],NULL,&icon);
}

static void mark_carousel_ready(void)
{
    static bool reported;
    if (reported) return;
    reported=true;
    cha_handoff_note("first game carousel frame");
    const char *runtime=getenv("CHA_LIST_RUN");
    char path[192];
    if (runtime && snprintf(path,sizeof(path),"%s/ready",runtime)<(int)sizeof(path)) {
        int fd=open(path,O_WRONLY|O_CREAT|O_CLOEXEC,0600);
        if (fd>=0) close(fd);
    }
}

struct ListChoice { unsigned id; char title[124]; };

static bool list_id(const char *text, unsigned *result)
{
    unsigned value=0, digits=0;
    for (; *text; ++text) {
        if (*text<'0' || *text>'9' || digits==3) return false;
        value=value*10+(unsigned)(*text-'0');
        ++digits;
    }
    if (!digits) return false;
    *result=value;
    return true;
}

static unsigned read_list_choices(const char *session, struct ListChoice *choices, unsigned limit)
{
    char path[192];
    if (snprintf(path,sizeof(path),"%s/choices.tsv",session)>=(int)sizeof(path)) return 0;
    FILE *file=fopen(path,"r");
    if (!file) return 0;
    unsigned count=0;
    char line[180];
    while (count<limit && fgets(line,sizeof(line),file)) {
        char *title=strchr(line,'\t');
        if (!title) continue;
        *title++=0;
        title[strcspn(title,"\r\n")]=0;
        if (!list_id(line,&choices[count].id) || !*title) continue;
        snprintf(choices[count].title,sizeof(choices[count].title),"%.*s",
                 (int)sizeof(choices[count].title)-1,title);
        ++count;
    }
    fclose(file);
    return count;
}

static void paint_list_picker(void *renderer, void *font, const struct rect *area,
                              const struct ListChoice *choices, unsigned count,
                              unsigned selected, unsigned current, unsigned first, bool failed)
{
    const struct rect background={0,0,area->w,area->h};
    color(renderer,(struct color){13,23,52,255});
    sdl.fill(renderer,&background);
    int cell=area->h/16, left=area->w/6, width=area->w*2/3;
    unsigned last=count+1<first+11?count+1:first+11;
    options_label(renderer,font,"Select games list",left,area->h/12,width,white);
    for (unsigned i=first;i<last;++i) {
        int y=area->h/6+(int)(i-first)*cell;
        char text[152];
        if (i==count) snprintf(text,sizeof(text),"Back");
        else snprintf(text,sizeof(text),"%s%s",choices[i].title,choices[i].id==current?" (Current)":"");
        options_label(renderer,font,text,left,y,width,i==selected?yellow:white);
    }
    options_label(renderer,font,failed?"Could not switch lists. Try again.":"Up/down: Choose   Action: Select   Coin: Back",
                  left,area->h*9/10,width,white);
    sdl.present(renderer);
}

static void choose_list(void *renderer, const struct rect *area)
{
    const char *session=getenv("CHA_LIST_SESSION"), *active=getenv("CHA_LIST_CURRENT");
    struct ListChoice choices[64];
    unsigned current;
    if (!session || !active || !list_id(active,&current)) return;
    unsigned count=read_list_choices(session,choices,64), selected=0;
    if (count<2 || area->h<190) return;
    while (selected<count-1 && choices[selected].id!=current) ++selected;
    unsigned first=selected<11 ? 0 : selected-10;
    void *font=sdl.open_font("assets/fonts/Helvetica LT 77 Bold Condensed.ttf",area->h/30);
    if (!font) return;
    bool armed=false, redraw=true, failed=false;
    int previous=0;
    struct color original=white;
    sdl.get_color(renderer,&original.r,&original.g,&original.b,&original.a);
    union sdl_event event;
    if (list_joystick) {
        while (true) {
            if (redraw) {
                paint_list_picker(renderer,font,area,choices,count,selected,current,first,failed);
                redraw=false;
            }
            if (pump_events(&event)) { sdl.push_event(&event); break; }
            unsigned buttons=list_buttons();
            int y=list_axis(1), x=list_axis(0);
            int direction=y>12000 ? 1 : y<-12000 ? -1 : 0;
            if (!armed) {
                armed=!buttons && !direction && x>=-12000 && x<=12000;
            } else if (buttons & 128u) {
                break;
            } else if (buttons & 63u) {
                if (selected==count || choices[selected].id==current) break;
                char path[192];
                if (snprintf(path,sizeof(path),"%s/request",session)<(int)sizeof(path)) {
                    FILE *request=fopen(path,"w");
                    if (request) {
                        int written=fprintf(request,"%u\n",choices[selected].id);
                        if (!fclose(request) && written>0) {
                            list_switch_pending=true;
                            list_switch_time=fel_monotonic_ms();
                            break;
                        }
                    }
                }
                armed=false;
                redraw=failed=true;
            } else if (direction && direction!=previous) {
                selected=direction>0?(selected+1)%(count+1):(selected+count)%(count+1);
                if (selected<first) first=selected;
                else if (selected>=first+11) first=selected-10;
                if (count>=10 && first>count-10) first=count-10;
                redraw=true;
            }
            previous=direction;
            sdl.delay(25);
        }
    }
    color(renderer,original);
    sdl.close_font(font);
}
