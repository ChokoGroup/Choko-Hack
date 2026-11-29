/* Link against the CHA's SDL2 and SDL2_image. */
#include "../src/frontend/portrait.c"
#include <assert.h>

extern void *SDL_CreateRGBSurfaceFrom(void *, int, int, int, int,
                                      uint32_t, uint32_t, uint32_t, uint32_t);
extern void *SDL_CreateSoftwareRenderer(void *);
extern void *SDL_CreateTexture(void *, uint32_t, int, int, int);
extern void SDL_UnlockTexture(void *);
extern void SDL_RenderPresent(void *);
extern int SDL_SetRenderDrawColor(void *, uint8_t, uint8_t, uint8_t, uint8_t);

enum { WIDTH=896, HEIGHT=512, SIDE_WIDTH=(WIDTH-HEIGHT*3/4)/2 };
static uint32_t pixels[WIDTH*HEIGHT];

static bool accept_game(const Game *game)
{
    return game != NULL;
}

static void *load_stock(void *renderer, const char *root, const char *file)
{
    char path[512];
    assert(snprintf(path,sizeof(path),"%s/opt/capcom/assets/retro/%s",root,file)<(int)sizeof(path));
    void *surface=IMG_Load(path);
    assert(surface);
    void *texture=SDL_CreateTextureFromSurface(renderer,surface);
    SDL_FreeSurface(surface);
    assert(texture);
    return texture;
}

static uint32_t side_checksum(void)
{
    uint32_t value=0;
    for (int y=0;y<HEIGHT;y++) {
        for (int x=0;x<SIDE_WIDTH;x++) {
            uint32_t color=pixels[y*WIDTH+x]&0xffffff;
            if (x>0 && x<SIDE_WIDTH-1)
                assert(color==(pixels[y*WIDTH+WIDTH-1-x]&0xffffff));
            value=value*31u+color;
        }
    }
    return value;
}

int main(int argc, char **argv)
{
    assert(argc==2);
    real_load=accept_game;
    const Game vertical={.path="dimahoo.zip"}, landscape={.path="1944.zip"};
    const char *styles[]={"ribbed","classic","modern"};
    uint32_t sums[3]={0};
    for (unsigned mode=0;mode<3;mode++) {
        assert(setenv("CHA_PORTRAIT_BEZEL",styles[mode],1)==0);
        void *surface=SDL_CreateRGBSurfaceFrom(pixels,WIDTH,HEIGHT,32,WIDTH*4,
                                               0xff0000,0xff00,0xff,0);
        assert(surface);
        void *renderer=SDL_CreateSoftwareRenderer(surface);
        assert(renderer);
        void *stock[STOCK_BEZEL_COUNT];
        for (unsigned i=0;i<STOCK_BEZEL_COUNT;i++)
            stock[i]=load_stock(renderer,argv[1],stock_bezel_files[i]);
        void *game=SDL_CreateTexture(renderer,0x15151002,1,4,4); /* RGB565 */
        assert(game);
        assert(unsetenv("CHA_FORCE_PORTRAIT_BEZEL")==0);
        assert(load_game(&vertical));
        rotation=1;
        void *buffer;
        int pitch;
        assert(SDL_LockTexture(game,NULL,&buffer,&pitch)==0);
        for (int y=0;y<4;y++)
            for (int x=0;x<4;x++)
                ((uint16_t *)((char *)buffer+y*pitch))[x]=0x07e0;
        SDL_UnlockTexture(game);
        Rect screen={0,0,WIDTH,HEIGHT}, corner={0,0,100,100};
        assert(SDL_SetRenderDrawColor(renderer,0,0,0,255)==0);
        assert(SDL_RenderClear(renderer)==0);
        assert(SDL_RenderCopy(renderer,game,NULL,&screen)==0);
        SDL_RenderPresent(renderer);
        assert(side_checksum()==0 && !portrait_panel.texture);
        for (unsigned i=0;i<STOCK_BEZEL_COUNT;i++) {
            assert(SDL_RenderClear(renderer)==0);
            assert(SDL_RenderCopy(renderer,stock[i],NULL,&corner)==0);
            assert(SDL_RenderCopy(renderer,game,NULL,&screen)==0);
            SDL_RenderPresent(renderer);
            uint32_t actual=side_checksum();
            assert(actual!=0 && portrait_panel.texture);
            if (!i) sums[mode]=actual;
            else assert(actual==sums[mode]);
            assert((pixels[HEIGHT/2*WIDTH+WIDTH/2]&0xffffff)==0x00ff00);
        }
        assert(setenv("CHA_FORCE_PORTRAIT_BEZEL","On",1)==0);
        assert(load_game(&vertical));
        rotation=1;
        assert(SDL_LockTexture(game,NULL,&buffer,&pitch)==0);
        SDL_UnlockTexture(game);
        assert(SDL_RenderClear(renderer)==0);
        assert(SDL_RenderCopy(renderer,game,NULL,&screen)==0);
        SDL_RenderPresent(renderer);
        assert(side_checksum()==sums[mode] && portrait_panel.texture);
        assert(load_game(&landscape));
        assert(SDL_RenderClear(renderer)==0);
        assert(!portrait_panel.texture);
        assert(SDL_RenderCopy(renderer,game,NULL,&screen)==0);
        SDL_RenderPresent(renderer);
        assert(!portrait_panel.texture);
        assert(SDL_RenderClear(renderer)==0);
        assert(SDL_RenderCopy(renderer,stock[0],NULL,&corner)==0);
        SDL_RenderPresent(renderer);
        unsigned occupied=0;
        for (int y=0;y<100;y++)
            for (int x=0;x<100;x++)
                occupied+=!!(pixels[y*WIDTH+x]&0xffffff);
        assert(occupied>0);
        SDL_DestroyRenderer(renderer);
        SDL_FreeSurface(surface);
    }
    assert(sums[0]!=sums[1] && sums[0]!=sums[2] && sums[1]!=sums[2]);
    puts("PASS all three portrait styles follow the native bezel or can be forced, and landscape retains factory artwork");
    return 0;
}
